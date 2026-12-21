import SwiftUI
import JARVISCore
import JARVISServices

struct ContentView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var intelligence: ApplicationCore

    @AppStorage("rotatingEarth") private var rotatingEarth = false

    var body: some View {
        ZStack {
            // 1. Deep space midnight navy background + atmospheric flares + subtle orbital arcs
            CosmicBackdropView()
            if appState.selectedDestination == .home && !rotatingEarth {
                Projection(active: intelligence.isGenerating)
            }

            // 2. Main shell matching reference layout:
            //    Top bar full width, Sidebar tall floating on left,
            //    Destination view + bottom InputBar sharing right workspace.
            VStack(spacing: 0) {
                TopStatusBar()
                    .frame(height: 72)

                HStack(alignment: .top, spacing: 20) {
                    VStack(spacing: 8) {
                        SidebarView()
                        SignalBars(active: intelligence.isGenerating).frame(height: 24)
                    }.frame(width: 204)

                    VStack(spacing: 9) {
                        destinationView
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                        if appState.selectedDestination != .camera { InputBar() }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 14)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .overlay(
            // Subtle luminous blue window perimeter rim (matches reference screenshot)
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            JARVISTheme.Colors.cyan.opacity(0.32),
                            JARVISTheme.Colors.blue.opacity(0.22),
                            JARVISTheme.Colors.cyan.opacity(0.18),
                            JARVISTheme.Colors.blue.opacity(0.30)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
                .ignoresSafeArea(.container, edges: .top)
                .allowsHitTesting(false)
        )
        .frame(minWidth: 1050, minHeight: 650)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var destinationView: some View {
        switch appState.selectedDestination {
        case .home: HomeView()
        case .conversations: ConversationsView()
        case .computer: ComputerView()
        case .camera: CameraView()
        case .memory: MemoryView()
        case .activity: ActivityView()
        case .skills: SkillsView()
        case .intelligence: IntelligenceView()
        case .settings: SettingsView()
        }
    }
}

// MARK: - Cosmic Backdrop

private struct CosmicBackdropView: View {
    var body: some View {
        ZStack {
            // Base deep midnight navy -> near-black
            LinearGradient(
                colors: [
                    Color(red: 0.008, green: 0.024, blue: 0.068),
                    Color(red: 0.004, green: 0.014, blue: 0.042),
                    Color(red: 0.006, green: 0.020, blue: 0.058)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // Central electric-blue core flare behind Earth (rich midnight-blue depth across ultrawide)
            RadialGradient(
                colors: [
                    Color(red: 0.05, green: 0.44, blue: 0.96).opacity(0.34),
                    Color(red: 0.02, green: 0.22, blue: 0.64).opacity(0.22),
                    Color(red: 0.01, green: 0.09, blue: 0.30).opacity(0.12),
                    Color.clear
                ],
                center: UnitPoint(x: 0.50, y: 0.46),
                startRadius: 40,
                endRadius: 820
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // Pedestal reflection glow pool at bottom center
            RadialGradient(
                colors: [
                    Color(red: 0.04, green: 0.52, blue: 1.0).opacity(0.28),
                    Color(red: 0.02, green: 0.24, blue: 0.66).opacity(0.14),
                    Color.clear
                ],
                center: UnitPoint(x: 0.50, y: 0.78),
                startRadius: 16,
                endRadius: 420
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // Sweeping fine background orbital arcs + subtle cosmic dust particles
            Canvas { context, size in
                let center = CGPoint(x: size.width * 0.51, y: size.height * 0.46)

                // Subtle wide background orbital ellipses
                let arcs: [(rx: CGFloat, ry: CGFloat, angle: Double, alpha: Double)] = [
                    (size.width * 0.34, size.height * 0.22, -0.32, 0.11),
                    (size.width * 0.40, size.height * 0.16, 0.26, 0.09),
                    (size.width * 0.27, size.height * 0.36, 0.42, 0.08),
                    (size.width * 0.45, size.height * 0.26, -0.10, 0.06)
                ]

                for arc in arcs {
                    var path = Path()
                    path.addEllipse(in: CGRect(x: -arc.rx, y: -arc.ry, width: arc.rx * 2, height: arc.ry * 2))
                    var transform = CGAffineTransform(translationX: center.x, y: center.y)
                    transform = transform.rotated(by: arc.angle)
                    context.stroke(
                        path.applying(transform),
                        with: .color(Color(red: 0.25, green: 0.75, blue: 1.0).opacity(arc.alpha)),
                        lineWidth: 0.85
                    )
                }

                // Deterministic subtle star / energy dust particles around center
                var seed: UInt64 = 0x5A17_C0DE_9182_7364
                func nextRand() -> Double {
                    seed = seed &* 6364136223846793005 &+ 1442695040888963407
                    return Double((seed >> 33) & 0xFFFF) / 65535.0
                }

                for _ in 0..<115 {
                    let px = nextRand() * size.width
                    let py = nextRand() * size.height
                    let dx = (px - center.x) / (size.width * 0.45)
                    let dy = (py - center.y) / (size.height * 0.50)
                    let dist = sqrt(dx * dx + dy * dy)
                    let r = 0.6 + nextRand() * 1.4
                    let alpha = max(0.06, min(0.55, (1.15 - dist * 0.75) * (0.2 + nextRand() * 0.45)))
                    let dot = CGRect(x: px - r / 2, y: py - r / 2, width: r, height: r)
                    let tint = nextRand() > 0.35
                        ? Color(red: 0.45, green: 0.85, blue: 1.0)
                        : Color.white
                    context.fill(Path(ellipseIn: dot), with: .color(tint.opacity(alpha)))
                }

                // Faint bottom-left decorative audio bars fading under sidebar
                let barCount = 26
                let barWidth: CGFloat = 2.5
                let barGap: CGFloat = 3.0
                let baseY = size.height - 6
                for i in 0..<barCount {
                    let t = Double(i) / Double(barCount - 1)
                    let wave = sin(t * .pi) * (0.35 + 0.65 * abs(sin(Double(i) * 0.7)))
                    let h = max(3, CGFloat(wave * 24))
                    let x = 18 + CGFloat(i) * (barWidth + barGap)
                    let rect = CGRect(x: x, y: baseY - h, width: barWidth, height: h)
                    let path = Path(roundedRect: rect, cornerRadius: 1.2)
                    context.fill(
                        path,
                        with: .color(Color(red: 0.14, green: 0.62, blue: 1.0).opacity(0.18 + 0.28 * wave))
                    )
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)

            // Soft vignette for contrast at outer window corners
            RadialGradient(
                colors: [
                    Color.clear,
                    Color.black.opacity(0.38)
                ],
                center: .center,
                startRadius: 340,
                endRadius: 820
            )
            .ignoresSafeArea()
            .allowsHitTesting(false)
        }
    }
}

// MARK: - Top Status Bar

private struct TopStatusBar: View {
    @EnvironmentObject private var intelligence: ApplicationCore

    var body: some View {
        ZStack {
            // Centered Liquid Glass connectivity pill
            HStack(spacing: 8) {
                Circle()
                    .fill(backendIndicatorColor)
                    .frame(width: 8, height: 8)
                    .shadow(
                        color: backendIndicatorColor.opacity(0.8),
                        radius: 5
                    )

                Text(intelligence.backendStatus.isConnected ? "Online" : intelligence.backendStatus.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(JARVISTheme.Colors.textPrimary)

                Rectangle()
                    .fill(Color.white.opacity(0.22))
                    .frame(width: 1, height: 12)

                Text(intelligence.modelAvailability == .installed ? (intelligence.isGenerating ? "Thinking…" : "Ready to assist") : intelligence.backendStatus.isConnected ? "Check model" : intelligence.backendStatus.detail)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(JARVISTheme.Colors.textSecondary)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 7)
            .jarvisGlass(
                cornerRadius: JARVISTheme.Radius.pill,
                tint: JARVISTheme.Colors.cyan.opacity(0.55),
                glowIntensity: 0.85
            )

            // Left brand + Right telemetry clock
            HStack {
                // Leave room for macOS window traffic lights
                HStack(spacing: 11) {
                    MiniOrbEmblem(size: 36)

                    Text(JARVISIdentity.displayName)
                        .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(JARVISTheme.Colors.textPrimary)
                        .tracking(1.6)
                }
                .padding(.leading, 90)

                Spacer()

                TimelineView(.periodic(from: .now, by: 15)) { context in
                    HStack(spacing: 12) {
                        Image(systemName: "clock").foregroundStyle(.secondary)
                        Text(context.date.formatted(date: .omitted, time: .shortened))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(JARVISTheme.Colors.textPrimary.opacity(0.88))
                            .monospacedDigit()

                        Text(context.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                            .font(.system(size: 12.5, weight: .regular))
                            .foregroundStyle(JARVISTheme.Colors.textSecondary)
                        Image(systemName: "waveform").foregroundStyle(.cyan)
                    }
                }
                .padding(.trailing, 24)
            }
        }
    }

    private var backendIndicatorColor: Color {
        switch intelligence.backendStatus {
        case .connected:
            JARVISTheme.Colors.statusOnline
        case .disconnected, .unavailable:
            JARVISTheme.Colors.statusError
        case .notConfigured, .connecting:
            JARVISTheme.Colors.cyanBright
        }
    }

}

// MARK: - Shared Mini Orb Emblem

struct MiniOrbEmblem: View {
    var size: CGFloat = 28
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color.white.opacity(0.95),
                            JARVISTheme.Colors.cyanBright.opacity(0.88),
                            JARVISTheme.Colors.blue.opacity(0.65),
                            Color(red: 0.02, green: 0.12, blue: 0.35).opacity(0.9)
                        ],
                        center: .center,
                        startRadius: 0,
                        endRadius: size * 0.50
                    )
                )
                .frame(width: size * 0.72, height: size * 0.72)
                .blur(radius: 1.2)

            TimelineView(.animation(minimumInterval: 1.0 / 24, paused: reduced || phase != .active)) { tick in
                let angle = reduced ? 0 : tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 12) * 30
                ZStack {
            // Inner segmented ring
            Circle()
                .trim(from: 0.05, to: 0.42)
                .stroke(JARVISTheme.Colors.cyanBright.opacity(0.95), lineWidth: 1.2)
                .frame(width: size * 0.84, height: size * 0.84)
                .rotationEffect(.degrees(angle - 25))

            Circle()
                .trim(from: 0.55, to: 0.90)
                .stroke(JARVISTheme.Colors.blueElectric.opacity(0.9), lineWidth: 1.2)
                .frame(width: size * 0.84, height: size * 0.84)
                .rotationEffect(.degrees(15 - angle * 2))
                }
            }

            // Outer glowing ring
            Circle()
                .strokeBorder(
                    AngularGradient(
                        colors: [
                            JARVISTheme.Colors.cyanBright.opacity(0.9),
                            JARVISTheme.Colors.blue.opacity(0.35),
                            JARVISTheme.Colors.cyan.opacity(0.85),
                            JARVISTheme.Colors.blue.opacity(0.35),
                            JARVISTheme.Colors.cyanBright.opacity(0.9)
                        ],
                        center: .center
                    ),
                    lineWidth: 1.15
                )
                .frame(width: size, height: size)
        }
        .shadow(color: JARVISTheme.Colors.cyan.opacity(0.65), radius: size * 0.25)
    }
}

#Preview {
    ContentView()
        .environmentObject(AppState())
        .environmentObject(ApplicationCore())
        .environmentObject(VoiceCoordinator())
        .frame(width: 1440, height: 900)
}
