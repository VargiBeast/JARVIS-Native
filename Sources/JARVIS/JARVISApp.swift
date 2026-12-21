import AppKit
import Foundation
import SwiftUI
import JARVISCore
import JARVISServices

@main
struct JARVISApp: App {
    @NSApplicationDelegateAdaptor(JARVISApplicationDelegate.self) private var applicationDelegate
    @StateObject private var appState = AppState()
    @StateObject private var intelligence = ApplicationCore(configuration: JARVISApp.savedLocalModel())
    @StateObject private var voice = VoiceCoordinator(configuration: JARVISApp.savedVoice())
    @StateObject private var workspace = NativeWorkspace()
    @State private var workspaceReady = false

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
                .environmentObject(intelligence)
                .environmentObject(voice)
                .preferredColorScheme(.dark)
                .task { await appState.monitorSystemMetrics() }
                .task {
                    guard !workspaceReady else { return }
                    workspaceReady = true
                    voice.allowCloudSpeech = UserDefaults.standard.bool(forKey: "jarvis.voice.cloudConsent")
                    intelligence.nativeCommandHandler = { [weak workspace, weak voice] text in
                        guard let voice else { return false }
                        return workspace?.handle(text, voice: voice) ?? false
                    }
                }
                .onChange(of: voice.allowCloudSpeech) { _, allowed in
                    UserDefaults.standard.set(allowed, forKey: "jarvis.voice.cloudConsent")
                }
                .onChange(of: voice.configuration) { _, value in
                    if let data = try? JSONEncoder().encode(value) {
                        UserDefaults.standard.set(data, forKey: "jarvis.voice.configuration")
                    }
                }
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

    private static func savedVoice() -> VoiceConfiguration {
        let defaults = UserDefaults.standard
        var configuration = VoiceConfiguration.fromEnvironment()
        if let data = defaults.data(forKey: "jarvis.voice.configuration"),
           let stored = try? JSONDecoder().decode(VoiceConfiguration.self, from: data) {
            let env = ProcessInfo.processInfo.environment
            if env["JARVIS_AUTO_SPEAK"] == nil { configuration.autoSpeakEnabled = stored.autoSpeakEnabled }
            configuration.primaryTTS = stored.primaryTTS
            configuration.fallbackTTS = stored.fallbackTTS
            if env["JARVIS_STT"] == nil { configuration.primarySTT = stored.primarySTT }
            if env["FISH_VOICE_ID"] == nil { configuration.fishVoiceID = stored.fishVoiceID }
            if env["FISH_MODEL"] == nil { configuration.fishModel = stored.fishModel }
        }
        return configuration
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
