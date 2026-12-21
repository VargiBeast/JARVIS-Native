import AppKit
import SwiftUI
import JARVISServices

@main
struct JARVISApp: App {
    @NSApplicationDelegateAdaptor(JARVISApplicationDelegate.self) private var applicationDelegate
    @StateObject private var appState = AppState()
    @StateObject private var intelligence = ApplicationCore()
    @StateObject private var voice = VoiceCoordinator()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
                .environmentObject(intelligence)
                .environmentObject(voice)
                .preferredColorScheme(.dark)
                .task { await appState.monitorSystemMetrics() }
                .task {
                    await intelligence.refreshAvailability()
                    if intelligence.modelAvailability == .installed {
                        await intelligence.warmModel()
                    }
                }
                .task { await intelligence.initializeMemory() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(replacing: .newItem) { }
            HUDCommands()
        }

        Window("Floating assistant", id: "hud") {
            FloatingHUD()
                .environmentObject(intelligence)
                .environmentObject(voice)
                .preferredColorScheme(.dark)
                .task { await intelligence.initializeMemory() }
        }
        .windowResizability(.contentSize)
    }

    @MainActor
    private final class JARVISApplicationDelegate: NSObject, NSApplicationDelegate {
        func applicationDidFinishLaunching(_ notification: Notification) {
            NSApp.setActivationPolicy(.regular)
            Task { @MainActor in
                await Task.yield()
                NSApp.activate()
            }
        }
    }
}
