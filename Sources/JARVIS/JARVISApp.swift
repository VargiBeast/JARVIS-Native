import AppKit
import SwiftUI
import JARVISServices

@main
struct JARVISApp: App {
    @NSApplicationDelegateAdaptor(JARVISApplicationDelegate.self) private var applicationDelegate
    @StateObject private var appState = AppState()
    @StateObject private var intelligence = ApplicationCore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
                .environmentObject(intelligence)
                .preferredColorScheme(.dark)
                .task {
                    await appState.monitorSystemMetrics()
                }
                .task {
                    await intelligence.refreshAvailability()
                    // Preload model so the first reply is not cold-start bound.
                    if intelligence.modelAvailability == .installed {
                        await intelligence.warmModel()
                    }
                }
                .task {
                    await intelligence.initializeMemory()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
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
