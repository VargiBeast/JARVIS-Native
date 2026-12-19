import SwiftUI

/// Live View panel matching the reference visual.
/// ScreenCaptureKit streaming will replace the alpine desktop preview in a later milestone.
struct LiveViewPlaceholder: View {
    var body: some View {
        GlassPanel(
            cornerRadius: 16,
            padding: 12,
            tint: JARVISTheme.Colors.blue.opacity(0.55),
            glowIntensity: 1.0
        ) {
            VStack(alignment: .leading, spacing: 10) {
                // Header
                HStack(spacing: 8) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.9))

                    Text("LIVE VIEW")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.92))
                        .tracking(0.8)

                    Spacer()

                    Circle()
                        .fill(JARVISTheme.Colors.statusOnline)
                        .frame(width: 7, height: 7)
                        .shadow(color: JARVISTheme.Colors.statusOnline.opacity(0.85), radius: 4)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(JARVISTheme.Colors.cyanBright)
                            .frame(width: 5, height: 5)
                        Text("Live")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(JARVISTheme.Colors.textPrimary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(Color(red: 0.08, green: 0.30, blue: 0.56).opacity(0.65))
                            .overlay(
                                Capsule().strokeBorder(JARVISTheme.Colors.cyan.opacity(0.45), lineWidth: 0.9)
                            )
                    )
                }

                // Dusk alpine lake desktop scene preview
                ZStack {
                    AlpineLakeScene()

                    // Mini macOS-style translucent dock hint along bottom
                    VStack {
                        Spacer()
                        HStack(spacing: 3.5) {
                            ForEach(Self.dockColors.indices, id: \.self) { idx in
                                RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                                    .fill(Self.dockColors[idx])
                                    .frame(width: 8, height: 8)
                            }
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3.5)
                        .background(
                            Capsule()
                                .fill(Color.black.opacity(0.32))
                                .overlay(
                                    Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.6)
                                )
                        )
                        .padding(.bottom, 5)
                    }

                    // Expand icon button bottom-right
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Image(systemName: "viewfinder")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.9))
                                .padding(6)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(Color.black.opacity(0.45))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8)
                                        )
                                )
                        }
                        .padding(7)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(JARVISTheme.Colors.borderBright.opacity(0.45), lineWidth: 0.9)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private static let dockColors: [Color] = [
        Color(red: 0.20, green: 0.65, blue: 1.0),
        Color(red: 0.95, green: 0.95, blue: 0.98),
        Color(red: 0.25, green: 0.78, blue: 0.98),
        Color(red: 0.15, green: 0.82, blue: 0.48),
        Color(red: 1.0, green: 0.35, blue: 0.40),
        Color(red: 0.98, green: 0.72, blue: 0.20),
        Color(red: 0.62, green: 0.42, blue: 0.98),
        Color(red: 0.22, green: 0.56, blue: 0.96),
        Color(red: 0.35, green: 0.40, blue: 0.48),
        Color(red: 0.82, green: 0.86, blue: 0.92)
    ]
}

private struct AlpineLakeScene: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let horizon = h * 0.64

            ZStack(alignment: .top) {
                // Twilight sky gradient (indigo -> lilac -> peach sunset)
                LinearGradient(
                    colors: [
                        Color(red: 0.18, green: 0.26, blue: 0.54),
                        Color(red: 0.44, green: 0.39, blue: 0.68),
                        Color(red: 0.82, green: 0.62, blue: 0.62),
                        Color(red: 0.94, green: 0.78, blue: 0.70)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: horizon)

                // Mirror lake gradient
                LinearGradient(
                    colors: [
                        Color(red: 0.66, green: 0.56, blue: 0.66),
                        Color(red: 0.28, green: 0.34, blue: 0.56),
                        Color(red: 0.10, green: 0.14, blue: 0.30)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: h - horizon)
                .offset(y: horizon)

                // Far ridge silhouettes
                Path { p in
                    p.move(to: CGPoint(x: 0, y: horizon))
                    p.addLine(to: CGPoint(x: w * 0.14, y: horizon - h * 0.18))
                    p.addLine(to: CGPoint(x: w * 0.28, y: horizon - h * 0.10))
                    p.addLine(to: CGPoint(x: w * 0.42, y: horizon - h * 0.24))
                    p.addLine(to: CGPoint(x: w * 0.60, y: horizon - h * 0.36))
                    p.addLine(to: CGPoint(x: w * 0.72, y: horizon - h * 0.20))
                    p.addLine(to: CGPoint(x: w * 0.86, y: horizon - h * 0.28))
                    p.addLine(to: CGPoint(x: w, y: horizon - h * 0.14))
                    p.addLine(to: CGPoint(x: w, y: horizon))
                    p.closeSubpath()
                }
                .fill(Color(red: 0.18, green: 0.21, blue: 0.39).opacity(0.85))

                // Main snow-capped hero peak (shadow side)
                Path { p in
                    p.move(to: CGPoint(x: w * 0.34, y: horizon))
                    p.addLine(to: CGPoint(x: w * 0.60, y: h * 0.11))
                    p.addLine(to: CGPoint(x: w * 0.84, y: horizon))
                    p.closeSubpath()
                }
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.16, green: 0.22, blue: 0.38),
                            Color(red: 0.08, green: 0.12, blue: 0.24)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                // Sunlit snow face on hero peak
                Path { p in
                    p.move(to: CGPoint(x: w * 0.60, y: h * 0.11))
                    p.addLine(to: CGPoint(x: w * 0.68, y: h * 0.32))
                    p.addLine(to: CGPoint(x: w * 0.61, y: h * 0.36))
                    p.addLine(to: CGPoint(x: w * 0.56, y: h * 0.44))
                    p.addLine(to: CGPoint(x: w * 0.46, y: h * 0.42))
                    p.closeSubpath()
                }
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.96, green: 0.90, blue: 0.90),
                            Color(red: 0.72, green: 0.74, blue: 0.88).opacity(0.85)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

                // Secondary left peak with snow rim
                Path { p in
                    p.move(to: CGPoint(x: 0, y: horizon))
                    p.addLine(to: CGPoint(x: w * 0.22, y: h * 0.32))
                    p.addLine(to: CGPoint(x: w * 0.46, y: horizon))
                    p.closeSubpath()
                }
                .fill(Color(red: 0.10, green: 0.14, blue: 0.27))

                Path { p in
                    p.move(to: CGPoint(x: w * 0.22, y: h * 0.32))
                    p.addLine(to: CGPoint(x: w * 0.31, y: h * 0.46))
                    p.addLine(to: CGPoint(x: w * 0.23, y: h * 0.48))
                    p.addLine(to: CGPoint(x: w * 0.16, y: h * 0.42))
                    p.closeSubpath()
                }
                .fill(Color(red: 0.82, green: 0.80, blue: 0.90).opacity(0.75))

                // Subtle lake peak reflection
                Path { p in
                    p.move(to: CGPoint(x: w * 0.38, y: horizon))
                    p.addLine(to: CGPoint(x: w * 0.60, y: horizon + (h - horizon) * 0.72))
                    p.addLine(to: CGPoint(x: w * 0.80, y: horizon))
                    p.closeSubpath()
                }
                .fill(Color(red: 0.12, green: 0.16, blue: 0.32).opacity(0.35))
                .blur(radius: 3)

                // Foreground shoreline pine band
                Path { p in
                    p.move(to: CGPoint(x: 0, y: horizon))
                    p.addLine(to: CGPoint(x: w * 0.18, y: horizon - 8))
                    p.addLine(to: CGPoint(x: w * 0.35, y: horizon - 2))
                    p.addLine(to: CGPoint(x: w * 0.68, y: horizon - 3))
                    p.addLine(to: CGPoint(x: w * 0.88, y: horizon - 10))
                    p.addLine(to: CGPoint(x: w, y: horizon - 4))
                    p.addLine(to: CGPoint(x: w, y: horizon + 3))
                    p.addLine(to: CGPoint(x: 0, y: horizon + 3))
                    p.closeSubpath()
                }
                .fill(Color(red: 0.04, green: 0.07, blue: 0.14))

                // Delicate horizontal water shimmer ripples
                ForEach(0..<6, id: \.self) { i in
                    Rectangle()
                        .fill(Color.white.opacity(0.06 - Double(i) * 0.008))
                        .frame(width: w * (0.55 - CGFloat(i) * 0.04), height: 1)
                        .offset(y: horizon + 8 + CGFloat(i) * 9)
                }
            }
        }
    }
}
