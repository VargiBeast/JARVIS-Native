import SwiftUI

/// Holographic Earth + energy orb centerpiece.
/// State-driven accent; not yet connected to real audio amplitude.
struct OrbVisualizerView: View {
    let state: AssistantState

    @State private var earthRotation: Double = 0
    @State private var ringRotation: Double = 0
    @State private var pulse: CGFloat = 1.0
    @State private var glowPulse: CGFloat = 0.7

    var body: some View {
        ZStack {
            // Outer atmospheric glow
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            accent.opacity(0.22),
                            accent.opacity(0.06),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 50,
                        endRadius: 170
                    )
                )
                .scaleEffect(glowPulse)
                .blur(radius: 8)

            // Pedestal / base rings (bottom)
            ForEach(0..<3, id: \.self) { i in
                Ellipse()
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                accent.opacity(0.0),
                                accent.opacity(0.45 - Double(i) * 0.12),
                                accent.opacity(0.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        lineWidth: 1.5
                    )
                    .frame(width: 160 + CGFloat(i) * 36, height: 28 + CGFloat(i) * 6)
                    .offset(y: 118 + CGFloat(i) * 8)
                    .opacity(0.7)
            }

            // Orbital rings
            ForEach(0..<4, id: \.self) { i in
                Circle()
                    .strokeBorder(
                        AngularGradient(
                            colors: [
                                accent.opacity(0.0),
                                accent.opacity(0.55 - Double(i) * 0.08),
                                accent.opacity(0.15),
                                accent.opacity(0.0)
                            ],
                            center: .center,
                            angle: .degrees(ringRotation + Double(i) * 35)
                        ),
                        lineWidth: i == 0 ? 1.8 : 1.1
                    )
                    .frame(
                        width: 210 - CGFloat(i) * 22,
                        height: 210 - CGFloat(i) * 22
                    )
                    .rotation3DEffect(
                        .degrees(62),
                        axis: (x: 1, y: 0, z: 0)
                    )
                    .rotationEffect(.degrees(ringRotation * (i % 2 == 0 ? 1 : -0.65)))
            }

            // Energy core glow
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white.opacity(0.95),
                            accent,
                            JARVISTheme.Colors.blue.opacity(0.5),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: 70
                    )
                )
                .frame(width: 140, height: 140)
                .scaleEffect(pulse)
                .shadow(color: accent.opacity(0.55), radius: 28, x: 0, y: 0)

            // Earth disc
            ZStack {
                // Ocean base
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color(red: 0.08, green: 0.28, blue: 0.55),
                                Color(red: 0.03, green: 0.12, blue: 0.28)
                            ],
                            center: .center,
                            startRadius: 0,
                            endRadius: 55
                        )
                    )

                // Continents suggestion via layered arcs
                Circle()
                    .fill(
                        AngularGradient(
                            colors: [
                                Color(red: 0.12, green: 0.42, blue: 0.38).opacity(0.7),
                                Color(red: 0.08, green: 0.25, blue: 0.45).opacity(0.4),
                                Color(red: 0.18, green: 0.48, blue: 0.32).opacity(0.65),
                                Color(red: 0.06, green: 0.20, blue: 0.40).opacity(0.5),
                                Color(red: 0.12, green: 0.42, blue: 0.38).opacity(0.7)
                            ],
                            center: .center
                        )
                    )
                    .opacity(0.85)

                // City lights / grid
                Circle()
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5)

                // Latitude lines
                ForEach([-0.45, 0.0, 0.45], id: \.self) { y in
                    Ellipse()
                        .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.6)
                        .frame(width: 100, height: 100 * (1 - abs(y) * 0.9))
                        .offset(y: y * 40)
                }

                // Longitude suggestion
                Ellipse()
                    .strokeBorder(Color.cyan.opacity(0.12), lineWidth: 0.6)
                    .frame(width: 40, height: 100)
                    .rotationEffect(.degrees(earthRotation * 0.3))
            }
            .frame(width: 100, height: 100)
            .clipShape(Circle())
            .overlay(
                Circle()
                    .strokeBorder(
                        LinearGradient(
                            colors: [Color.white.opacity(0.35), Color.clear, accent.opacity(0.3)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.2
                    )
            )
            .rotationEffect(.degrees(earthRotation * 0.2))
            .shadow(color: accent.opacity(0.4), radius: 16)
        }
        .onAppear {
            withAnimation(JARVISTheme.Animation.orbPulse) {
                pulse = 1.05
                glowPulse = 1.0
            }
            withAnimation(JARVISTheme.Animation.orbRotate) {
                earthRotation = 360
            }
            withAnimation(JARVISTheme.Animation.ringRotate) {
                ringRotation = 360
            }
        }
    }

    private var accent: Color {
        switch state {
        case .idle: return JARVISTheme.Colors.cyan
        case .listening: return JARVISTheme.Colors.cyan
        case .thinking: return JARVISTheme.Colors.blue
        case .speaking: return JARVISTheme.Colors.cyan
        case .executing: return JARVISTheme.Colors.blue
        case .waiting: return JARVISTheme.Colors.blueSoft
        case .error: return JARVISTheme.Colors.statusError
        }
    }
}

#Preview {
    ZStack {
        JARVISTheme.Colors.backgroundPrimary
        OrbVisualizerView(state: .idle)
            .frame(width: 360, height: 360)
    }
    .preferredColorScheme(.dark)
}
