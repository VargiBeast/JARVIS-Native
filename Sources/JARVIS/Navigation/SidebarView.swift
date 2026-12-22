import SwiftUI
import JARVISCore

struct SidebarView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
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
                .padding(.horizontal, 4)
                .padding(.top, 12)
            }
            .scrollIndicators(.hidden)

            Spacer(minLength: 8).frame(height: 8)

            // Bottom separator inside floating glass sidebar
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color.clear,
                            JARVISTheme.Colors.borderMedium.opacity(0.7),
                            Color.clear
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 1)
                .padding(.horizontal, 14)
                .padding(.bottom, 6)

            // Footer version emblem
            ZStack(alignment: .topTrailing) {
                HStack(spacing: 11) {
                    AmbientCore(level: 0, active: false).frame(width: 34, height: 34)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(JARVISIdentity.displayName) v\(JARVISIdentity.version)")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(JARVISTheme.Colors.textPrimary)
                        Text("Native for macOS")
                            .font(.system(size: 10.5, weight: .regular))
                            .foregroundStyle(JARVISTheme.Colors.textSecondary.opacity(0.78))
                    }

                    Spacer(minLength: 0)
                }

                Image(systemName: "info.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(JARVISTheme.Colors.cyan.opacity(0.65))
                    .padding(.top, 2)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(.blue.opacity(0.13), in: RoundedRectangle(cornerRadius: 15))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .jarvisGlass(
            cornerRadius: JARVISTheme.Radius.lg,
            tint: JARVISTheme.Colors.blue.opacity(0.55),
            glowIntensity: 0.9
        )
    }
}

private struct SidebarItem: View {
    let destination: NavigationDestination
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 15) {
                Image(systemName: iconName)
                    .font(.system(size: isSelected ? 27 : 25, weight: isSelected ? .semibold : .regular))
                    .frame(width: 35, height: 35)
                    .foregroundStyle(
                        isSelected
                            ? Color(red: 0.72, green: 0.95, blue: 1.0)
                            : Color(red: 0.80, green: 0.88, blue: 0.98).opacity(0.84)
                    )
                    .shadow(color: isSelected ? JARVISTheme.Colors.cyan.opacity(0.75) : .clear, radius: 6)

                VStack(alignment: .leading, spacing: 2) {
                    Text(destination.title)
                        .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? .white : JARVISTheme.Colors.textPrimary.opacity(0.86))
                    Text(destination.subtitle)
                        .font(.system(size: 10.2, weight: .regular))
                        .foregroundStyle(
                            isSelected
                                ? Color(red: 0.82, green: 0.93, blue: 1.0).opacity(0.88)
                                : JARVISTheme.Colors.textTertiary
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.92)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(background)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }

    private var iconName: String {
        switch destination {
        case .home: return isSelected ? "house.fill" : "house"
        case .conversations: return isSelected ? "ellipsis.bubble.fill" : "ellipsis.bubble"
        case .computer: return "desktopcomputer"
        case .camera: return isSelected ? "camera.fill" : "camera"
        case .memory: return isSelected ? "cylinder.split.1x2.fill" : "cylinder.split.1x2"
        case .activity: return "waveform.path.ecg"
        case .skills: return isSelected ? "star.fill" : "star"
        case .intelligence: return "brain"
        case .settings: return isSelected ? "gearshape.fill" : "gearshape"
        }
    }

    @ViewBuilder
    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        if isSelected {
            shape
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.14, green: 0.54, blue: 0.96).opacity(0.82),
                            Color(red: 0.08, green: 0.38, blue: 0.84).opacity(0.68),
                            Color(red: 0.06, green: 0.28, blue: 0.68).opacity(0.55)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    shape
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    JARVISTheme.Colors.cyanBright.opacity(0.95),
                                    JARVISTheme.Colors.blueElectric.opacity(0.65),
                                    JARVISTheme.Colors.cyan.opacity(0.80)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.25
                        )
                )
                .shadow(color: JARVISTheme.Colors.cyan.opacity(0.42), radius: 12, x: 0, y: 2)
        } else if isHovered {
            shape
                .fill(Color.white.opacity(0.06))
                .overlay(
                    shape.strokeBorder(JARVISTheme.Colors.borderSubtle, lineWidth: 0.8)
                )
        }
    }
}
