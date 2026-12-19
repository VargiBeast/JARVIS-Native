import SwiftUI

struct SidebarView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Branding
            HStack(spacing: JARVISTheme.Spacing.sm) {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [JARVISTheme.Colors.cyan, JARVISTheme.Colors.blue.opacity(0.4)],
                            center: .center,
                            startRadius: 0,
                            endRadius: 12
                        )
                    )
                    .frame(width: 22, height: 22)
                    .overlay(
                        Circle()
                            .strokeBorder(JARVISTheme.Colors.cyan.opacity(0.5), lineWidth: 1)
                    )

                VStack(alignment: .leading, spacing: 1) {
                    Text("J.A.R.V.I.S.")
                        .font(JARVISTheme.Typography.headline)
                        .foregroundStyle(JARVISTheme.Colors.textPrimary)
                    Text("Native")
                        .font(JARVISTheme.Typography.caption)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                }
            }
            .padding(.horizontal, JARVISTheme.Spacing.md)
            .padding(.top, JARVISTheme.Spacing.lg)
            .padding(.bottom, JARVISTheme.Spacing.lg)

            // Status indicator
            HStack(spacing: JARVISTheme.Spacing.xs) {
                Circle()
                    .fill(statusColor)
                    .frame(width: 6, height: 6)
                Text(appState.assistantState.displayName)
                    .font(JARVISTheme.Typography.caption)
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
            }
            .padding(.horizontal, JARVISTheme.Spacing.md)
            .padding(.bottom, JARVISTheme.Spacing.md)

            Divider()
                .background(JARVISTheme.Colors.borderSubtle)
                .padding(.bottom, JARVISTheme.Spacing.sm)

            // Navigation items
            VStack(spacing: 2) {
                ForEach(NavigationDestination.allCases) { destination in
                    SidebarItem(
                        destination: destination,
                        isSelected: appState.selectedDestination == destination
                    ) {
                        withAnimation(JARVISTheme.Animation.quick) {
                            appState.selectedDestination = destination
                        }
                    }
                }
            }
            .padding(.horizontal, JARVISTheme.Spacing.xs)

            Spacer()

            // Footer
            Text("v0.3.0 · Foundation")
                .font(JARVISTheme.Typography.caption)
                .foregroundStyle(JARVISTheme.Colors.textTertiary)
                .padding(.horizontal, JARVISTheme.Spacing.md)
                .padding(.bottom, JARVISTheme.Spacing.md)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(JARVISTheme.Colors.backgroundSecondary)
    }

    private var statusColor: Color {
        switch appState.assistantState {
        case .idle: return JARVISTheme.Colors.statusIdle
        case .error: return JARVISTheme.Colors.statusError
        default: return JARVISTheme.Colors.statusActive
        }
    }
}

private struct SidebarItem: View {
    let destination: NavigationDestination
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: JARVISTheme.Spacing.sm) {
                Image(systemName: destination.systemImage)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 20)
                    .foregroundStyle(isSelected ? JARVISTheme.Colors.cyan : JARVISTheme.Colors.textSecondary)

                Text(destination.title)
                    .font(JARVISTheme.Typography.callout)
                    .foregroundStyle(isSelected ? JARVISTheme.Colors.textPrimary : JARVISTheme.Colors.textSecondary)

                Spacer()
            }
            .padding(.horizontal, JARVISTheme.Spacing.sm)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: JARVISTheme.Radius.sm, style: .continuous)
                    .fill(isSelected ? JARVISTheme.Colors.cyan.opacity(0.12) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: JARVISTheme.Radius.sm, style: .continuous)
                    .strokeBorder(isSelected ? JARVISTheme.Colors.cyan.opacity(0.25) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}
