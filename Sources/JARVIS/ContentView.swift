import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ZStack {
            // Deep space background
            JARVISTheme.Colors.backgroundPrimary
                .ignoresSafeArea()

            // Soft radial glow behind center
            RadialGradient(
                colors: [
                    JARVISTheme.Colors.blue.opacity(0.12),
                    JARVISTheme.Colors.cyan.opacity(0.04),
                    Color.clear
                ],
                center: .center,
                startRadius: 80,
                endRadius: 520
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            VStack(spacing: 0) {
                // Top chrome
                TopStatusBar()

                HStack(spacing: 0) {
                    SidebarView()
                        .frame(width: 228)

                    // Main content
                    destinationView
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                // Floating input
                InputBar()
                    .padding(.horizontal, JARVISTheme.Spacing.lg)
                    .padding(.bottom, JARVISTheme.Spacing.md)
                    .padding(.top, JARVISTheme.Spacing.xs)
            }
        }
        .preferredColorScheme(.dark)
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

// MARK: - Top status bar

private struct TopStatusBar: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        HStack {
            HStack(spacing: JARVISTheme.Spacing.sm) {
                // Brand mark
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [JARVISTheme.Colors.cyan, JARVISTheme.Colors.blue.opacity(0.3)],
                                center: .center,
                                startRadius: 0,
                                endRadius: 14
                            )
                        )
                        .frame(width: 26, height: 26)
                    Circle()
                        .strokeBorder(JARVISTheme.Colors.cyan.opacity(0.5), lineWidth: 1)
                        .frame(width: 26, height: 26)
                }

                Text("J.A.R.V.I.S.")
                    .font(JARVISTheme.Typography.headline)
                    .foregroundStyle(JARVISTheme.Colors.textPrimary)
            }

            Spacer()

            // Connection pill
            HStack(spacing: 6) {
                Circle()
                    .fill(appState.isBackendConnected ? JARVISTheme.Colors.statusOnline : JARVISTheme.Colors.statusNeutral)
                    .frame(width: 7, height: 7)
                Text(appState.statusLabel)
                    .font(JARVISTheme.Typography.caption)
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .jarvisGlass(cornerRadius: JARVISTheme.Radius.pill, tint: nil)

            Spacer()

            // Clock placeholder (system time would be live later)
            Text(Date.now, style: .time)
                .font(JARVISTheme.Typography.caption)
                .foregroundStyle(JARVISTheme.Colors.textTertiary)
                .monospacedDigit()
        }
        .padding(.horizontal, JARVISTheme.Spacing.lg)
        .padding(.vertical, JARVISTheme.Spacing.sm)
    }
}

#Preview {
    ContentView()
        .environmentObject(AppState())
        .frame(width: 1440, height: 900)
}
