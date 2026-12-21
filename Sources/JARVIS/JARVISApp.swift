import AppKit
import SwiftUI
import JARVISCore
import JARVISServices

@main
struct JARVISApp: App {
    @NSApplicationDelegateAdaptor(JARVISApplicationDelegate.self) private var applicationDelegate
    @StateObject private var appState = AppState()
    @StateObject private var intelligence = ApplicationCore(configuration: JARVISApp.savedLocalModel())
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
                .onChange(of: intelligence.localConfiguration) { _, local in
                    UserDefaults.standard.set(local.host, forKey: "jarvis.ollama.host")
                    UserDefaults.standard.set(local.model, forKey: "jarvis.ollama.model")
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 740)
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

    private static func savedLocalModel() -> ModelConfiguration {
        let defaults = UserDefaults.standard
        guard let host = defaults.string(forKey: "jarvis.ollama.host"),
              let model = defaults.string(forKey: "jarvis.ollama.model") else { return ModelConfiguration() }
        let selection = ModelConfiguration(host: host, model: model)
        return selection.isLocalEndpoint ? selection : ModelConfiguration()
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
