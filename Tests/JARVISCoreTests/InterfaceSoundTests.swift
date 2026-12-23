import Foundation
import Testing
@testable import JARVISCore

@Test func soundPreferencesPersistAndClampWithoutChangingExistingPreferences() throws {
    let suite = "jarvis.tests.sound.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let store = NativePreferenceStore(defaults: defaults)
    #expect(store.loadInterfaceSound() == InterfaceSoundPreferences())
    store.saveContinuousVoice(true)
    var p = InterfaceSoundPreferences()
    p.enabled = false
    p.ambienceEnabled = false
    p.startupVolume = 2
    p.effectsVolume = -0.1
    p.masterVolume = 0.24
    store.saveInterfaceSound(p)
    let reopened = NativePreferenceStore(defaults: defaults)
    #expect(reopened.loadInterfaceSound() == p.normalized)
    #expect(reopened.prefersContinuousVoice)
    #expect(InterfaceSoundPreferences.level(.nan, fallback: 0.5) == 0.5)
}

@Test func soundPolicyStopsAudioDuringSpeechWakeAndPhoneAndOnlyLoopsWhenIdle() {
    var c = InterfaceSoundContext()
    #expect(!c.allowsAudio)
    c.foreground = true; c.visible = true
    #expect(c.allowsAudio)
    #expect(!c.allowsAmbience)
    c.launchFinished = true
    #expect(c.allowsEffects && c.allowsAmbience)
    c.working = true
    #expect(c.allowsEffects && !c.allowsAmbience)
    c.working = false
    c.voiceBusy = true
    #expect(!c.allowsAudio)
    c.voiceBusy = false; c.wakeEnabled = true
    #expect(!c.allowsAudio)
    c.wakeEnabled = false; c.phoneActive = true
    #expect(!c.allowsAudio)
    c.phoneActive = false; c.suspended = true
    #expect(!c.allowsAudio)
    c.suspended = false; c.visible = false
    #expect(!c.allowsAudio)
}
