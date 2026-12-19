import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ZStack {
            // Deep space base
            JARVISTheme.Colors.backgroundPrimary
                .ignoresSafeArea()

            // Stronger center atmosphere matching reference
            RadialGradient(
                colors: [
                    Color(red: 0.0, green: 0.45, blue: 0.85).opacity(0.22),
                    Color(red: 0.0, green: 0.25, blue: 0.55).opacity(0.10),
                    Color.clear
                ],
                center: UnitPoint(x: 0.48, y: 0.42),
                startRadius: 40,
                endRadius: 480
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // Secondary vignette
            RadialGradient(
                colors: [
                    Color.clear,
                    Color.black.opacity(0.45)
                ],
                center: .center,
                startRadius: 280,
                endRadius: 700
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                TopStatusBar()

                HStack(spacing: 0) {
                    SidebarView()
                        .frame(width: 220)

                    destinationView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                InputBar()
                    .padding(.horizontal, 28)
                    .padding(.bottom, 14)
                    .padding(.top, 4)
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var destinationView: some View {
        switch appState.selectedDestination {
        case .home: HomeView()
        case .conversations: ConversationsView()
        case .computer: ComputerView()
        case .memory: MemoryView()
        case .activity: ActivityView()
        case .skills: SkillsView()
        case .intelligence: IntelligenceView()
        case .settings: SettingsView()
        }
    }
}

private struct TopStatusBar: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack {
            HStack(spacing: 10) {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [JARVISTheme.Colors.cyan, JARVISTheme.Colors.blue.opacity(0.25)],
                                center: .center,
                                startRadius: 0,
                                endRadius: 14
                            )
                        )
                        .frame(width: 28, height: 28)
                    Circle()
                        .strokeBorder(JARVISTheme.Colors.cyan.opacity(0.55), lineWidth: 1)
                        .frame(width: 28, height: 28)
                }

                Text("J.A.R.V.I.S.")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(JARVISTheme.Colors.textPrimary)
                    .tracking(1)
            }

            Spacer()

            HStack(spacing: 6) {
                Circle()
                    .fill(appState.isBackendConnected ? JARVISTheme.Colors.statusOnline : JARVISTheme.Colors.statusNeutral)
                    .frame(width: 7, height: 7)
                Text(appState.statusLabel)
                    .font(JARVISTheme.Typography.caption)
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .jarvisGlass(cornerRadius: JARVISTheme.Radius.pill)

            Spacer()

            Text(Date.now, style: .time)
                .font(JARVISTheme.Typography.caption)
                .foregroundStyle(JARVISTheme.Colors.textTertiary)
                .monospacedDigit()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }
}

#Preview {
    ContentView()
        .environmentObject(AppState())
        .frame(width: 1440, height: 900)
}
