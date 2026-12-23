import Foundation

/// The soundscape is deliberately independent of speech settings and provider consent.
public struct InterfaceSoundPreferences: Equatable, Sendable {
    public var enabled = true
    public var startupEnabled = true
    public var effectsEnabled = true
    public var ambienceEnabled = true
    public var masterVolume = 0.65
    public var startupVolume = 0.72
    public var effectsVolume = 0.42
    public var ambienceVolume = 0.16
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

    public var allowsAudio: Bool {
        foreground && visible && !suspended && !voiceBusy && !wakeEnabled && !phoneActive
    }
    public var allowsEffects: Bool { allowsAudio && launchFinished }
    public var allowsAmbience: Bool { allowsEffects && !working }
}

