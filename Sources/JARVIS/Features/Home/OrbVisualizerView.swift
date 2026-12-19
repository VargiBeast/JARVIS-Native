import SwiftUI

/// Visual foundation for the holographic Earth + energy orb.
/// Not yet connected to real audio amplitude or AI state machines.
struct OrbVisualizerView: View {
    let state: AssistantState

    @State private var rotation: Double = 0
    @State private var pulse: CGFloat = 1.0
    @State private var ringPhase: Double = 0

    var body: some View {
        ZStack {
            // Outer atmospheric glow
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            accentColor.opacity(0.25),
                            accentColor.opacity(0.05),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 40,
                        endRadius: 140
                    )
                )
                .scaleEffect(pulse * 1.15)

            // Concentric rings
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .strokeBorder(
                        AngularGradient(
                            colors: [
                                accentColor.opacity(0.0),
                                accentColor.opacity(0.45 - Double(i) * 0.1),
                                accentColor.opacity(0.0)
                            ],
                            center: .center,
                            angle: .degrees(ringPhase + Double(i) * 40)
                        ),
                        lineWidth: 1.2
                    )
                    .frame(width: 200 - CGFloat(i) * 28, height: 200 - CGFloat(i) * 28)
                    .rotationEffect(.degrees(rotation * (i % 2 == 0 ? 1 : -0.7)))
            }

            // Core energy orb
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white.opacity(0.9),
                            accentColor,
                            JARVISTheme.Colors.blue.opacity(0.6),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: 55
                    )
                )
                .frame(width: 110, height: 110)
                .scaleEffect(pulse)
                .shadow(color: accentColor.opacity(0.6), radius: 24, x: 0, y: 0)

            // Simplified Earth disc (holographic suggestion)
            Circle()
                .fill(
                    AngularGradient(
                        colors: [
                            Color(red: 0.1, green: 0.35, blue: 0.55).opacity(0.7),
                            Color(red: 0.05, green: 0.2, blue: 0.35).opacity(0.5),
                            Color(red: 0.15, green: 0.45, blue: 0.4).opacity(0.6),
                            Color(red: 0.1, green: 0.35, blue: 0.55).opacity(0.7)
                        ],
                        center: .center
                    )
                )
                .frame(width: 72, height: 72)
                .overlay(
                    // Latitude / longitude suggestion lines
                    Circle()
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)
                )
                .overlay(
                    Ellipse()
                        .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5)
                        .frame(width: 72, height: 36)
                )
                .rotationEffect(.degrees(rotation * 0.15))
                .clipShape(Circle())
        }
        .onAppear {
            withAnimation(JARVISTheme.Animation.orbPulse) {
                pulse = 1.06
            }
            withAnimation(.linear(duration: 40).repeatForever(autoreverses: false)) {
                rotation = 360
            }
            withAnimation(.linear(duration: 12).repeatForever(autoreverses: false)) {
                ringPhase = 360
            }
        }
    }

    private var accentColor: Color {
        switch state {
        case .idle: return JARVISTheme.Colors.cyan.opacity(0.85)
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
            .frame(width: 300, height: 300)
    }
    .preferredColorScheme(.dark)
}
