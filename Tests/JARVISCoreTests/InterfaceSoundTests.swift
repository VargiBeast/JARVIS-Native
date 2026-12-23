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

@Test func manualSoundPreviewDoesNotDependOnWindowTitleOrLaunchState() {
    var context = InterfaceSoundContext()
    context.foreground = true
    #expect(context.allowsPreview && !context.allowsAudio && !context.allowsEffects)
    context.visible = true
    #expect(context.allowsPreview && context.allowsAudio && !context.allowsEffects)
    context.voiceBusy = true
    #expect(!context.allowsPreview && context.blockedReason != nil)
    context.voiceBusy = false; context.wakeEnabled = true
    #expect(!context.allowsPreview)
    context.wakeEnabled = false; context.phoneActive = true
    #expect(!context.allowsPreview)
    context.phoneActive = false; context.suspended = true
    #expect(!context.allowsPreview)
    context.suspended = false; context.foreground = false
    #expect(!context.allowsPreview)
}

@Test func soundAssetLocatorUnderstandsPackagedAndDevelopmentBundles() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let app = root.appendingPathComponent("JARVIS.app")
    let resources = app.appendingPathComponent("Contents/Resources/JARVIS_JARVIS.bundle/Contents/Resources")
    try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
    let startup = resources.appendingPathComponent("startup.wav")
    try Data([1]).write(to: startup)
    #expect(InterfaceSoundAssets.locate("startup", appURL: app, resourceURL: nil, executableURL: nil) == startup)
    #expect(InterfaceSoundAssets.locate("ambient", appURL: app, resourceURL: nil, executableURL: nil) == nil)
    let dev = root.appendingPathComponent("debug")
    let bundle = dev.appendingPathComponent("JARVIS_JARVIS.bundle")
    try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
    let click = bundle.appendingPathComponent("click.wav")
    try Data([1]).write(to: click)
    #expect(InterfaceSoundAssets.locate("click", appURL: dev, resourceURL: nil, executableURL: dev.appendingPathComponent("JARVIS")) == click)
    #expect(InterfaceSoundAssets.locate("../startup", appURL: app, resourceURL: nil, executableURL: nil) == nil)
}

@Test func auroraResolvesBothMacBundleLayouts() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    for layout in ["JARVIS_JARVIS.bundle", "JARVIS_JARVIS.bundle/Contents/Resources"] {
        let app = root.appendingPathComponent(UUID().uuidString)
        let resources = app.appendingPathComponent("Contents/Resources").appendingPathComponent(layout)
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        for ext in ["mp4", "mp3"] {
            let file = resources.appendingPathComponent("Aurora." + ext)
            try Data([42]).write(to: file)
            #expect(InterfaceSoundAssets.aurora(ext, appURL: app, resourceURL: nil, executableURL: nil) == file)
        }
        #expect(InterfaceSoundAssets.aurora("wav", appURL: app, resourceURL: nil, executableURL: nil) == nil)
    }
}

@Test func auroraAlignsToLiveCoreWhenWindowSizeChanges() {
    for size in [CGSize(width: 760, height: 620), CGSize(width: 1440, height: 900),
                 CGSize(width: 2520, height: 1080), CGSize(width: 900, height: 1200)] {
        let rect = CGRect(x: size.width / 2 - 140, y: size.height / 2 - 220, width: 320, height: 320)
        let pose = AuroraDock.pose(viewport: size, target: rect)
        #expect(size.width / 2 + pose.offset.width == rect.midX)
        #expect(size.height / 2 + pose.offset.height == rect.midY)
        #expect(abs(min(size.width, size.height) * 0.175 * pose.scale - rect.width * 0.62) < 0.01)
    }
    #expect(AuroraDock.pose(viewport: .zero, target: nil).scale == 1)
}
