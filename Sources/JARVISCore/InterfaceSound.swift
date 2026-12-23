import Foundation

/// The soundscape is deliberately independent of speech settings and provider consent.
public struct InterfaceSoundPreferences: Equatable, Sendable {
    public var enabled = true
    public var startupEnabled = true
    public var effectsEnabled = true
    public var ambienceEnabled = true
    public var masterVolume = 0.8
    public var startupVolume = 0.90
    public var effectsVolume = 0.65
    public var ambienceVolume = 0.32
    public init() {}

    public static func level(_ value: Double, fallback: Double) -> Double {
        value.isFinite ? max(0, min(1, value)) : fallback
    }

    public var normalized: Self {
        var result = self
        let fallback = Self()
        result.masterVolume = Self.level(masterVolume, fallback: fallback.masterVolume)
        result.startupVolume = Self.level(startupVolume, fallback: fallback.startupVolume)
        result.effectsVolume = Self.level(effectsVolume, fallback: fallback.effectsVolume)
        result.ambienceVolume = Self.level(ambienceVolume, fallback: fallback.ambienceVolume)
        return result
    }
}

public enum InterfaceSoundCue: String, CaseIterable, Sendable {
    case click, navigate, send, complete, notice, warning, dismiss
}

/// Never feed local microphone capture, speech playback or the clap listener
/// with generated UI audio. Ambient music additionally requires a visible
/// foreground interface, a finished intro and an idle assistant.
public struct InterfaceSoundContext: Equatable, Sendable {
    public var foreground = false
    public var visible = false
    public var suspended = false
    public var voiceBusy = false
    public var wakeEnabled = false
    public var phoneActive = false
    public var working = false
    public var launchFinished = false
    public init() {}

    /// Explicit preview is independent of window titles and the animation state.
    public var allowsPreview: Bool {
        foreground && !suspended && !voiceBusy && !wakeEnabled && !phoneActive
    }
    public var allowsAudio: Bool { allowsPreview && visible }
    public var blockedReason: String? {
        if suspended { return "Mac session is suspended." }
        if phoneActive { return "Audio paused during a phone call." }
        if voiceBusy { return "Audio paused for the microphone or speaking voice." }
        if wakeEnabled { return "Audio paused for double-clap. Disable it in Desktop & Wake to listen." }
        if !foreground { return "Bring JARVIS to the foreground." }
        return nil
    }
    public var allowsEffects: Bool { allowsAudio && launchFinished }
    public var allowsAmbience: Bool { allowsEffects && !working }
}


/// Resolve the actual SwiftPM layout directly. Shipped apps use Contents/Resources,
/// whereas development builds keep the resource bundle next to the executable.
public enum InterfaceSoundAssets {
    public static let names = ["startup", "ambient"] + InterfaceSoundCue.allCases.map(\.rawValue)
    public static func locate(_ name: String, appURL: URL, resourceURL: URL?, executableURL: URL?) -> URL? {
        guard names.contains(name) else { return nil }
        return resource(name + ".wav", appURL: appURL, resourceURL: resourceURL, executableURL: executableURL)
    }

    public static func aurora(_ ext: String, appURL: URL, resourceURL: URL?, executableURL: URL?) -> URL? {
        guard ext == "mp4" || ext == "mp3" else { return nil }
        return resource("Aurora." + ext, appURL: appURL, resourceURL: resourceURL, executableURL: executableURL)
    }

    private static func resource(_ filename: String, appURL: URL, resourceURL: URL?, executableURL: URL?) -> URL? {
        var roots = [appURL.appendingPathComponent("Contents/Resources"), appURL]
        if let resourceURL { roots.insert(resourceURL, at: 0) }
        if let executableURL { roots.append(executableURL.deletingLastPathComponent()) }
        for root in roots {
            let bundle = root.appendingPathComponent("JARVIS_JARVIS.bundle")
            for directory in [bundle.appendingPathComponent("Contents/Resources"), bundle, root] {
                for candidate in [directory.appendingPathComponent("Soundscape"), directory] {
                    let file = candidate.appendingPathComponent(filename)
                    if FileManager.default.isReadableFile(atPath: file.path) { return file }
                }
            }
        }
        return nil
    }
}
