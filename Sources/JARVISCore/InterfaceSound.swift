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

extension NativePreferenceStore {
    public static func readInterfaceSound(from d: UserDefaults) -> InterfaceSoundPreferences {
        var p = InterfaceSoundPreferences()
        let prefix = "jarvis.sound."
        p.enabled = d.object(forKey: prefix + "enabled") as? Bool ?? p.enabled
        p.startupEnabled = d.object(forKey: prefix + "startup") as? Bool ?? p.startupEnabled
        p.effectsEnabled = d.object(forKey: prefix + "effects") as? Bool ?? p.effectsEnabled
        p.ambienceEnabled = d.object(forKey: prefix + "ambience") as? Bool ?? p.ambienceEnabled
        p.masterVolume = d.object(forKey: prefix + "masterVolume") as? Double ?? p.masterVolume
        p.startupVolume = d.object(forKey: prefix + "startupVolume") as? Double ?? p.startupVolume
        p.effectsVolume = d.object(forKey: prefix + "effectsVolume") as? Double ?? p.effectsVolume
        p.ambienceVolume = d.object(forKey: prefix + "ambienceVolume") as? Double ?? p.ambienceVolume
        return p.normalized
    }

    public static func writeInterfaceSound(_ settings: InterfaceSoundPreferences, to d: UserDefaults) {
        let p = settings.normalized, prefix = "jarvis.sound."
        d.set(p.enabled, forKey: prefix + "enabled")
        d.set(p.startupEnabled, forKey: prefix + "startup")
        d.set(p.effectsEnabled, forKey: prefix + "effects")
        d.set(p.ambienceEnabled, forKey: prefix + "ambience")
        d.set(p.masterVolume, forKey: prefix + "masterVolume")
        d.set(p.startupVolume, forKey: prefix + "startupVolume")
        d.set(p.effectsVolume, forKey: prefix + "effectsVolume")
        d.set(p.ambienceVolume, forKey: prefix + "ambienceVolume")
    }
}
