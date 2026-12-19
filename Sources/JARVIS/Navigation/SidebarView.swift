import SwiftUI

struct SidebarView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 3) {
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
            .padding(.horizontal, JARVISTheme.Spacing.sm)
            .padding(.top, JARVISTheme.Spacing.sm)

            Spacer()

            HStack(spacing: JARVISTheme.Spacing.xs) {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [JARVISTheme.Colors.cyan, JARVISTheme.Colors.blue.opacity(0.3)],
                                center: .center,
                                startRadius: 0,
                                endRadius: 10
                            )
                        )
                        .frame(width: 18, height: 18)
                    Circle()
                        .strokeBorder(JARVISTheme.Colors.cyan.opacity(0.6), lineWidth: 1)
                        .frame(width: 18, height: 18)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("J.A.R.V.I.S. v5.0")
                        .font(JARVISTheme.Typography.caption)
                        .foregroundStyle(JARVISTheme.Colors.textSecondary)
                    Text("Smarter. Faster. Closer.")
                        .font(JARVISTheme.Typography.micro)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                }
            }
            .padding(.horizontal, JARVISTheme.Spacing.md)
            .padding(.vertical, JARVISTheme.Spacing.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .jarvisGlass(cornerRadius: JARVISTheme.Radius.md)
            .padding(.horizontal, JARVISTheme.Spacing.sm)
            .padding(.bottom, JARVISTheme.Spacing.md)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            JARVISTheme.Colors.backgroundSecondary.opacity(0.65)
        )
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [
                            JARVISTheme.Colors.cyan.opacity(0.15),
                            JARVISTheme.Colors.borderSubtle,
                            Color.clear
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 1)
        }
    }
}

private struct SidebarItem: View {
    let destination: NavigationDestination
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: JARVISTheme.Spacing.sm) {
                Image(systemName: destination.systemImage)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 22)
                    .foregroundStyle(isSelected ? JARVISTheme.Colors.cyan : JARVISTheme.Colors.textSecondary)

                VStack(alignment: .leading, spacing: 1) {
                    Text(destination.title)
                        .font(JARVISTheme.Typography.callout)
                        .foregroundStyle(isSelected ? JARVISTheme.Colors.textPrimary : JARVISTheme.Colors.textSecondary)
                    Text(destination.subtitle)
                        .font(JARVISTheme.Typography.micro)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, JARVISTheme.Spacing.sm)
            .padding(.vertical, 10)
            .background(background)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }

    @ViewBuilder
    private var background: some View {
        if isSelected {
            RoundedRectangle(cornerRadius: JARVISTheme.Radius.sm, style: .continuous)
                .fill(JARVISTheme.Colors.cyan.opacity(0.14))
                .overlay(
                    RoundedRectangle(cornerRadius: JARVISTheme.Radius.sm, style: .continuous)
                        .strokeBorder(JARVISTheme.Colors.cyan.opacity(0.35), lineWidth: 1)
                )
        } else if isHovered {
            RoundedRectangle(cornerRadius: JARVISTheme.Radius.sm, style: .continuous)
                .fill(Color.white.opacity(0.04))
        }
    }
}
