import AppKit
import AVFoundation
import Combine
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
    @Published private(set) var assetStatus = "48 kHz · 24-bit stereo"
    private var context = InterfaceSoundContext()
    private var startup: AVAudioPlayer?
    private var ambience: AVAudioPlayer?
    private var effects: [InterfaceSoundCue: AVAudioPlayer] = [:]
    private var currentEffect: InterfaceSoundCue?
    private var preview: AVAudioPlayer?
    private var previewName: String?
    private var pauseTask: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private var lastEffectAt = -Double.infinity

    init() {
        preferences = NativePreferenceStore().loadInterfaceSound()
    }

    private var settings: InterfaceSoundPreferences { preferences.normalized }
    private static var resources: Bundle {
        Bundle.main.url(forResource: "JARVIS_JARVIS", withExtension: "bundle")
            .flatMap { Bundle(url: $0) } ?? Bundle.module
    }
    private func makePlayer(_ name: String) -> AVAudioPlayer? {
        let bundle = Self.resources
        guard let url = bundle.url(forResource: name, withExtension: "wav", subdirectory: "Soundscape")
                ?? bundle.url(forResource: name, withExtension: "wav") else {
            assetStatus = "Sound pack unavailable — render audio before building."
            return nil
        }
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            guard player.prepareToPlay() else { assetStatus = "Audio output unavailable"; return nil }
            return player
        } catch {
            assetStatus = "Sound pack could not be decoded"
            return nil
        }
    }

    func update(_ next: InterfaceSoundContext) {
        guard context != next else { return }
        context = next
        reconcile()
    }

    /// Called synchronously from the actual speech/capture entry points,
    /// before either service opens its device. No fade can leak into capture.
    func silenceImmediately() {
        context.voiceBusy = true
        stopAll()
    }

    func beginStartup() {
        context.launchFinished = false
        stopAll()
        guard context.allowsAudio, settings.enabled, settings.startupEnabled,
              settings.masterVolume > 0, settings.startupVolume > 0 else { return }
        if startup == nil { startup = makePlayer("startup") }
        startup?.currentTime = 0
        startup?.volume = Float(settings.masterVolume * settings.startupVolume)
        startup?.play()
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
        player.play()
    }

    /// Preview obeys the same audio-safety rules and persisted gain controls.
    func audition(_ name: String) {
        guard ["startup", "ambient", "click", "navigate", "complete", "notice", "warning"].contains(name),
              context.allowsEffects, settings.enabled, settings.masterVolume > 0 else { return }
        clearPreview()
        ambience?.pause()
        currentEffect.flatMap { effects[$0] }?.stop()
        guard let player = makePlayer(name) else { return }
        let gain = name == "startup" ? settings.startupVolume : name == "ambient" ? settings.ambienceVolume : settings.effectsVolume
        player.volume = Float(settings.masterVolume * gain)
        preview = player; previewName = name
        player.play()
        let duration = min(player.duration, name == "ambient" ? 8 : player.duration)
        previewTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(duration)) } catch { return }
            self?.stopPreview()
        }
    }

    func stopPreview() {
        clearPreview()
        reconcile()
    }

    private func clearPreview() {
        previewTask?.cancel(); previewTask = nil
        preview?.stop(); preview = nil; previewName = nil
    }

    private func stopAll() {
        pauseTask?.cancel(); pauseTask = nil
        startup?.stop(); startup?.currentTime = 0
        ambience?.pause(); ambience?.volume = 0
        effects.values.forEach { $0.stop() }
        currentEffect = nil
        clearPreview()
    }

    private func reconcile() {
        let p = settings
        guard context.allowsAudio, p.enabled, p.masterVolume > 0 else {
            stopAll(); return
        }
        if context.launchFinished || !p.startupEnabled || p.startupVolume == 0 {
            endStartup()
        } else { startup?.volume = Float(p.masterVolume * p.startupVolume) }
        if !p.effectsEnabled || !context.allowsEffects || p.effectsVolume == 0 {
            effects.values.forEach { $0.stop() }; currentEffect = nil
        } else if let currentEffect {
            effects[currentEffect]?.volume = Float(p.masterVolume * p.effectsVolume)
        }
        if let name = previewName, preview?.isPlaying == true {
            let gain = name == "startup" ? p.startupVolume : name == "ambient" ? p.ambienceVolume : p.effectsVolume
            preview?.volume = Float(p.masterVolume * gain)
            return
        }
        if context.allowsAmbience && p.ambienceEnabled && p.ambienceVolume > 0 {
            pauseTask?.cancel(); pauseTask = nil
            if ambience == nil { ambience = makePlayer("ambient"); ambience?.numberOfLoops = -1 }
            guard let player = ambience else { return }
            if !player.isPlaying {
                player.volume = 0
                player.play()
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
