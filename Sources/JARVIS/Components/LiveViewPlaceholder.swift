import SwiftUI

/// Live View panel matching the reference visual.
struct LiveViewPlaceholder: View {
    var body: some View {
        GlassPanel(padding: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label("LIVE VIEW", systemImage: "camera.viewfinder")
                        .font(JARVISTheme.Typography.micro)
                        .foregroundStyle(JARVISTheme.Colors.textTertiary)
                        .tracking(0.6)

                    Spacer()

                    HStack(spacing: 4) {
                        Circle()
                            .fill(JARVISTheme.Colors.statusOnline)
                            .frame(width: 6, height: 6)
                        Text("Live")
                            .font(JARVISTheme.Typography.micro)
                            .foregroundStyle(JARVISTheme.Colors.statusOnline)
                    }
                }

                ZStack {
                    // Scenic placeholder (mountain lake at dusk)
                    LinearGradient(
                        colors: [
                            Color(red: 0.15, green: 0.25, blue: 0.55),
                            Color(red: 0.4, green: 0.35, blue: 0.7),
                            Color(red: 0.85, green: 0.55, blue: 0.45),
                            Color(red: 0.2, green: 0.35, blue: 0.6)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )

                    // Simple mountain silhouettes
                    VStack {
                        Spacer()
                        HStack(alignment: .bottom, spacing: 0) {
                            MountainShape()
                                .fill(Color(red: 0.15, green: 0.2, blue: 0.35).opacity(0.9))
                                .frame(height: 70)
                            MountainShape()
                                .fill(Color(red: 0.25, green: 0.3, blue: 0.45).opacity(0.8))
                                .frame(height: 90)
                            MountainShape()
                                .fill(Color(red: 0.18, green: 0.22, blue: 0.38).opacity(0.85))
                                .frame(height: 60)
                        }
                    }

                    // Reflection hint
                    VStack {
                        Spacer()
                        Rectangle()
                            .fill(Color.white.opacity(0.08))
                            .frame(height: 30)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

private struct MountainShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
