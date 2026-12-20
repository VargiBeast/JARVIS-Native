import SwiftUI
import JARVISServices

@main
struct JARVISApp: App {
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
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
