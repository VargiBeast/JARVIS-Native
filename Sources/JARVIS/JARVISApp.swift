import AppKit
import SwiftUI
import JARVISCore
import JARVISServices

/// The same program doubles as the closed-off worker that runs forged tools.
@main
@MainActor
enum JARVISMain {
    static func main() {
        if CommandLine.arguments.contains(ForgeRunner.flag) { ForgeRunner.serve() } else { JARVISApp.main() }
    }
}

struct JARVISApp: App {
    @NSApplicationDelegateAdaptor(JARVISApplicationDelegate.self) private var applicationDelegate
    private var runtime: AmbientRuntime { applicationDelegate.runtime }
    var body: some Scene {
        Window("J.A.R.V.I.S.", id: "main") {
            ContentView()
                .environmentObject(runtime)
                .environmentObject(runtime.appState)
                .environmentObject(runtime.intelligence)
                .environmentObject(runtime.voice)
                .environmentObject(runtime.updater)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1100, height: 710)
        .commands { CommandGroup(replacing: .newItem) { }; HUDCommands() }
        MenuBarExtra("J.A.R.V.I.S.", systemImage: "waveform.circle") {
            AmbientMenu(runtime: runtime, voice: runtime.voice, sounds: runtime.sounds, updater: runtime.updater)
        }
    }
}

@MainActor
final class JARVISApplicationDelegate: NSObject, NSApplicationDelegate {
    let runtime = AmbientRuntime()
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        runtime.start()
        // A launch receipt is written only after the main run loop remains alive.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if NativeUpdateInstaller.confirmRelaunch() { self?.runtime.updater.recordSuccessfulInstallation() }
            else if let failure = UpdateFailure.read(ProcessInfo.processInfo.arguments) { self?.runtime.updater.recordFailedInstallation(failure) }
        }
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        runtime.refreshSoundscape()
        runtime.updater.checkAutomaticallyIfNeeded()
    }
    func applicationDidResignActive(_ notification: Notification) { runtime.refreshSoundscape() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) { runtime.shutdown() }
}

private struct AmbientMenu: View {
    @ObservedObject var runtime: AmbientRuntime
    @ObservedObject var voice: VoiceCoordinator
    @ObservedObject var sounds: Soundscape
    @ObservedObject var updater: UpdateController
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Text(runtime.wakeStatus)
        Text("Voice: " + voice.status.phase.rawValue.capitalized)
        Divider()
        Button("Desktop HUD", systemImage: "rectangle.on.rectangle") { runtime.dashboard.show(runtime: runtime); NSApp.activate() }
        Button("Listen now", systemImage: "mic") { runtime.pressVoiceButton() }
        Button("Background tasks (\(runtime.pendingWorkCount))", systemImage: "checklist") { openWindow(id: "main"); NSApp.activate(); runtime.submit("show tasks") }
        Button(runtime.continuousVoiceActive ? "End continuous mic" : "Continuous mic", systemImage: "mic.fill") { runtime.toggleContinuousVoice() }
        Button(runtime.preferences.wakeEnabled ? "Disable double-clap" : "Enable double-clap") {
            runtime.enableClap(!runtime.preferences.wakeEnabled)
        }
        Button("Cancel / emergency stop", role: .destructive) { runtime.stopAll() }
        Divider()
        Button(sounds.preferences.enabled ? "Mute interface audio" : "Enable interface audio", systemImage: "speaker.wave.2") {
            sounds.preferences.enabled.toggle()
        }
        Button("Open J.A.R.V.I.S.") { openWindow(id: "main"); NSApp.activate() }
        Button(updater.badge ?? "Check for Updates…", systemImage: "arrow.triangle.2.circlepath") {
            openWindow(id: "main"); NSApp.activate(); runtime.updater.check()
        }
        Button("Ambient settings") { runtime.showSettings = true; openWindow(id: "main"); NSApp.activate() }
        Divider()
        Button("Quit J.A.R.V.I.S.") { NSApp.terminate(nil) }
    }
}
