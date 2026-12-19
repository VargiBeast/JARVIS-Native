import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: 220)

            Divider()
                .background(JARVISTheme.Colors.borderSubtle)

            // Main content
            VStack(spacing: 0) {
                destinationView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                InputBar()
            }
            .background(JARVISTheme.Colors.backgroundPrimary)
        }
        .background(JARVISTheme.Colors.backgroundPrimary)
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var destinationView: some View {
        switch appState.selectedDestination {
        case .home:
            HomeView()
        case .conversations:
            ConversationsView()
        case .computer:
            ComputerView()
        case .memory:
            MemoryView()
        case .activity:
            ActivityView()
        case .skills:
            SkillsView()
        case .intelligence:
            IntelligenceView()
        case .settings:
            SettingsView()
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AppState())
        .frame(width: 1280, height: 800)
        .preferredColorScheme(.dark)
}
