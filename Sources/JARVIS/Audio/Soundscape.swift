import AVFoundation
import Combine
import Foundation
import JARVISCore

/// Owns only original interface audio. Speech retains its separate playback
/// service. Players are bounded and reused; no per-frame audio work.
@MainActor
final class Soundscape: ObservableObject {
    private let store = NativePreferenceStore()
    @Published var preferences: InterfaceSoundPreferences {
        didSet {
            store.saveInterfaceSound(preferences)
            reconcile()
        }
    }
    @Published private(set) var assetStatus = "Checking installed sound pack…"
    @Published private(set) var playbackStatus = "Ready"
    @Published private(set) var activePreview: String?
    @Published private(set) var previewBlockedReason: String?
    private var context = InterfaceSoundContext()
    private var startup: AVAudioPlayer?
    private weak var movie: AVPlayer?

    static func auroraURL(_ ext: String) -> URL? {
        let app = Bundle.main
        return InterfaceSoundAssets.aurora(ext, appURL: app.bundleURL,
                                           resourceURL: app.resourceURL, executableURL: app.executableURL)
    }

    func attachMovie(_ player: AVPlayer) {
        stopAll()
        context.launchFinished = false
        movie = player
        updateMovieVolume()
    }

    func detachMovie(_ player: AVPlayer) {
        if movie === player { movie = nil }
    }

    private func updateMovieVolume() {
        let p = settings
        movie?.volume = Float(p.masterVolume * p.startupVolume)
        movie?.isMuted = !context.allowsAudio || context.launchFinished || !p.enabled || !p.startupEnabled
    }
    private var ambience: AVAudioPlayer?
    private var effects: [InterfaceSoundCue: AVAudioPlayer] = [:]
    private var currentEffect: InterfaceSoundCue?
    private var preview: AVAudioPlayer?
    private var previewName: String?
    private var pauseTask: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private var lastEffectAt = -Double.infinity
    private var assetURLs: [String: URL] = [:]

    init() {
        preferences = NativePreferenceStore().loadInterfaceSound()
        verifyAssets()
    }

    private var settings: InterfaceSoundPreferences { preferences.normalized }
    private func assetURL(_ name: String) -> URL? {
        if let cached = assetURLs[name] { return cached }
        guard let url = InterfaceSoundAssets.locate(name, appURL: Bundle.main.bundleURL,
            resourceURL: Bundle.main.resourceURL, executableURL: Bundle.main.executableURL) else { return nil }
        assetURLs[name] = url
        return url
    }

    func verifyAssets() {
        assetURLs.removeAll(keepingCapacity: true)
        let missing = InterfaceSoundAssets.names.filter { assetURL($0) == nil }
        assetStatus = missing.isEmpty ? "9 of 9 installed · 48 kHz · 24-bit stereo" : "Missing audio: " + missing.joined(separator: ", ")
    }

    private func makePlayer(_ name: String) -> AVAudioPlayer? {
        guard let url = assetURL(name) else {
            verifyAssets()
            playbackStatus = "Cannot find " + name + ".wav in this installation."
            return nil
        }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            // Decode now so the first click or startup beat is not delayed by
            // lazy preparation. Keep the player even if the device is not ready.
            player.prepareToPlay()
            return player
        } catch {
            playbackStatus = "Cannot open " + name + ".wav: " + error.localizedDescription
            return nil
        }
    }

    @discardableResult private func start(_ player: AVAudioPlayer) -> Bool {
        if player.play() {
            return true
        }
        playbackStatus = "macOS could not start audio playback. Check System Settings → Sound → Output."
        return false
    }

    func update(_ next: InterfaceSoundContext) {
        guard context != next else { return }
        context = next
        previewBlockedReason = next.blockedReason
        reconcile()
    }

    /// Called synchronously from the actual speech/capture entry points,
    /// before either service opens its device. No fade can leak into capture.
    func silenceImmediately() {
        context.voiceBusy = true
        previewBlockedReason = context.blockedReason
        stopAll()
    }

    func beginStartup() {
        context.launchFinished = false
        stopAll()
        guard context.allowsPreview, settings.enabled, settings.startupEnabled,
              settings.masterVolume > 0, settings.startupVolume > 0 else { return }
        if startup == nil { startup = makePlayer("startup") }
        startup?.currentTime = 0
        startup?.volume = Float(settings.masterVolume * settings.startupVolume)
        if let startup { start(startup) }
    }

    func endStartup() {
        startup?.stop()
        startup?.currentTime = 0
        // LaunchSequence owns the finish state. The runtime enables ambience
        // only after the view actually leaves initialization.
    }

    func play(_ cue: InterfaceSoundCue) {
        guard context.allowsEffects, settings.enabled, settings.effectsEnabled,
              settings.masterVolume > 0, settings.effectsVolume > 0,
              preview?.isPlaying != true else { return }
        let now = ProcessInfo.processInfo.systemUptime
        // Prevent key repeat, overlapping popup events, or chatter.
        if cue == .click && now-lastEffectAt < 0.12 { return }
        if effects[cue] == nil { effects[cue] = makePlayer(cue.rawValue) }
        guard let player = effects[cue] else { return }
        if let currentEffect { effects[currentEffect]?.stop() }
        currentEffect = cue; lastEffectAt = now
        player.currentTime = 0
        player.volume = Float(settings.masterVolume * settings.effectsVolume)
        start(player)
    }

    /// Explicit previews ignore intro/visibility and individual category on/off
    /// switches; they still obey the master switch, safe volume, and live capture.
    func audition(_ name: String) {
        guard InterfaceSoundAssets.names.contains(name) else { return }
        guard settings.enabled else { playbackStatus = "Interface audio is off."; return }
        if let reason = context.blockedReason { playbackStatus = reason; return }
        guard settings.masterVolume > 0 else { playbackStatus = "Master volume is zero."; return }
        let gain = name == "startup" ? settings.startupVolume : name == "ambient" ? settings.ambienceVolume : settings.effectsVolume
        guard gain > 0 else { playbackStatus = "Raise this sound's volume before previewing."; return }
        let player: AVAudioPlayer?
        if name == "startup", UserDefaults.standard.object(forKey: "jarvis.auroraMovie") as? Bool != false,
           let url = Self.auroraURL("mp3") {
            player = try? AVAudioPlayer(contentsOf: url)
            if player == nil { playbackStatus = "Could not open the Aurora score." }
        } else if name == "startup" {
            if startup == nil { startup = makePlayer("startup") }
            player = startup
        } else if name == "ambient" {
            if ambience == nil { ambience = makePlayer("ambient") }
            player = ambience
        } else if let cue = InterfaceSoundCue(rawValue: name) {
            if effects[cue] == nil { effects[cue] = makePlayer(cue.rawValue) }
            player = effects[cue]
        } else {
            player = makePlayer(name)
        }
        guard let player else { return }
        clearPreview()
        pauseTask?.cancel(); pauseTask = nil
        ambience?.pause()
        startup?.stop()
        currentEffect.flatMap { effects[$0] }?.stop()
        player.currentTime = 0
        if name == "ambient" { player.numberOfLoops = 0 }
        player.volume = Float(settings.masterVolume * gain)
        guard start(player) else {
            if name == "ambient" { player.numberOfLoops = -1 }
            return
        }
        playbackStatus = "Playing " + name.capitalized + " via macOS audio output."
        preview = player; previewName = name; activePreview = name
        let duration = min(player.duration, name == "ambient" ? 12 : player.duration)
        previewTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(duration)) } catch { return }
            self?.stopPreview()
        }
    }

    func stopPreview() {
        let hadPreview = activePreview != nil
        clearPreview()
        if hadPreview { playbackStatus = "Preview finished or stopped." }
        reconcile()
    }

    private func clearPreview() {
        previewTask?.cancel(); previewTask = nil
        if previewName == "ambient" { ambience?.numberOfLoops = -1 }
        preview?.stop(); preview = nil; previewName = nil; activePreview = nil
    }

    private func stopAll() {
        movie?.isMuted = true
        pauseTask?.cancel(); pauseTask = nil
        startup?.stop(); startup?.currentTime = 0
        ambience?.pause(); ambience?.volume = 0
        effects.values.forEach { $0.stop() }
        currentEffect = nil
        if activePreview != nil { playbackStatus = context.blockedReason ?? "Playback paused." }
        clearPreview()
    }

    private func reconcile() {
        updateMovieVolume()
        let p = settings
        guard context.allowsPreview, p.enabled, p.masterVolume > 0 else {
            stopAll(); return
        }
        if let name = previewName, preview?.isPlaying == true {
            let gain = name == "startup" ? p.startupVolume : name == "ambient" ? p.ambienceVolume : p.effectsVolume
            preview?.volume = Float(p.masterVolume * gain)
            return
        }
        guard context.allowsAudio else { stopAll(); return }
        if context.launchFinished || !p.startupEnabled || p.startupVolume == 0 {
            endStartup()
        } else { startup?.volume = Float(p.masterVolume * p.startupVolume) }
        if !p.effectsEnabled || !context.allowsEffects || p.effectsVolume == 0 {
            effects.values.forEach { $0.stop() }; currentEffect = nil
        } else if let currentEffect {
            effects[currentEffect]?.volume = Float(p.masterVolume * p.effectsVolume)
        }
        if context.allowsAmbience && p.ambienceEnabled && p.ambienceVolume > 0 {
            pauseTask?.cancel(); pauseTask = nil
            if ambience == nil { ambience = makePlayer("ambient") }
            guard let player = ambience else { return }
            player.numberOfLoops = -1
            if !player.isPlaying {
                player.volume = 0
                guard start(player) else { return }
            }
            player.setVolume(Float(p.masterVolume*p.ambienceVolume), fadeDuration: 0.55)
        } else if let player = ambience, player.isPlaying, pauseTask == nil {
            player.setVolume(0, fadeDuration: 0.22)
            pauseTask = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .milliseconds(240)) } catch { return }
                self?.ambience?.pause()
                self?.pauseTask = nil
            }
        }
    }
}
