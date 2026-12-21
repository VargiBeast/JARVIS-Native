import SwiftUI
import AppKit
import JARVISServices
import JARVISCore

@MainActor enum DashboardArt {
    private static let bundle = Bundle.main.url(forResource: "JARVIS_JARVIS", withExtension: "bundle")
        .flatMap { Bundle(url: $0) } ?? Bundle.module

    static let projection = load("Projection")
    static let twilight = load("Twilight")

    private static func load(_ name: String) -> Image {
        if let url = bundle.url(forResource: name, withExtension: "png"),
           let image = NSImage(contentsOf: url) { return Image(nsImage: image) }
        return Image(name, bundle: bundle)
    }
}

struct Projection: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @EnvironmentObject private var voice: VoiceCoordinator

    private var energy: Double {
        switch voice.status.phase {
        case .listening: return min(1, 0.3 + Double(voice.status.inputLevel) * 6)
        case .speaking, .transcribing, .processing: return 0.95
        default: return active ? 0.8 : 0.12
        }
    }

    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width * 0.515, geo.size.height * 0.94, max(420, (geo.size.width - 790) * 1.65))
            ZStack {
                DashboardArt.projection
                    .resizable()
                    .mask(RadialGradient(colors: [.white, .white, .clear], center: .center,
                                         startRadius: d * 0.25, endRadius: d * 0.54))
                if !reduceMotion {
                    EarthSceneView(accent: .systemCyan, sphereOnly: true)
                        .frame(width: d * 0.558, height: d * 0.558)
                        .mask(RadialGradient(colors: [.white, .clear], center: .center,
                                             startRadius: d * 0.234, endRadius: d * 0.278))
                        .offset(y: -d * 0.074)
                }
                OrbitalLights(energy: energy, tint: voice.status.phase == .listening ? .mint : .cyan)
                Ellipse()
                    .fill(.cyan.opacity(active ? 0.62 : 0.18))
                    .frame(width: d * 0.32, height: d * 0.035)
                    .blur(radius: 12).blendMode(.plusLighter)
                    .offset(y: d * 0.268)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: active)
                VStack(spacing: d * 0.006) {
                    Text("J.A.R.V.I.S.")
                        .font(.system(size: d * 0.056, weight: .medium, design: .rounded))
                        .tracking(d * 0.007)
                        .scaleEffect(x: 1.35, y: 1)
                    Text("YOUR PERSONAL ASSISTANT")
                        .font(.system(size: d * 0.018, weight: .semibold))
                        .tracking(d * 0.0058)
                }
                .foregroundStyle(.white.gradient)
                .shadow(color: .blue, radius: 7)
                .background(Ellipse().fill(.black.opacity(0.79)).frame(width: d * 0.52, height: d * 0.14).blur(radius: 18))
            }
            .frame(width: d, height: d)
            .position(x: geo.size.width / 2, y: geo.size.height * 0.49)
        }.allowsHitTesting(false)
    }
}

struct SignalBars: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var voice: VoiceCoordinator
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.08, paused: reduced || phase != .active)) { tick in
            let listening = voice.status.phase == .listening
            let gain = listening ? min(1, 0.09 + Double(voice.status.inputLevel) * 8) : (active || voice.status.phase == .speaking ? 1.0 : 0.62)
            Canvas { context, size in
                let t = reduced ? 0 : tick.date.timeIntervalSinceReferenceDate * (gain > 0.7 ? 6 : 2)
                for i in 0..<32 {
                    let x = CGFloat(i) / 32
                    let amplitude = abs(sin(Double(i) * 5.8 + t) * cos(Double(i) * 1.32 - t))
                    let distance = (Double(x) - 0.67) * 4
                    let h = 2 + (size.height - 2) * CGFloat(gain * amplitude * exp(-distance * distance))
                    context.fill(Path(CGRect(x: x * size.width, y: size.height - h, width: 2, height: h)), with: .color(.cyan))
                }
            }
        }.shadow(color: .blue, radius: 4).accessibilityHidden(true)
    }
}

private struct OrbitalLights: View {
    let energy: Double
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduced || phase != .active)) { frame in
            Canvas { context, size in
                let time = reduced ? 0 : frame.date.timeIntervalSinceReferenceDate
                let d = Double(size.width)
                func light(_ x: Double, _ y: Double, _ radius: Double, _ alpha: Double) {
                    let point = CGPoint(x: x * d, y: y * d)
                    let r = radius * d
                    let rect = CGRect(x: point.x - r, y: point.y - r, width: 2*r, height: 2*r)
                    context.fill(Path(ellipseIn: rect), with: .radialGradient(
                        Gradient(colors: [.white.opacity(alpha), tint.opacity(alpha * 0.72), .clear]),
                        center: point, startRadius: 0, endRadius: r))
                }
                for i in 0..<60 {
                    let seed = Double(i)
                    let x = 0.5 + 0.46 * sin(seed * 72.17)
                    let y = 0.43 + 0.4 * cos(seed * 31.51)
                    guard hypot(x - 0.5, y - 0.43) > 0.29 else { continue }
                    light(x, y, 0.003, 0.42 + 0.36 * sin(time * 1.8 + seed))
                }
                for i in 0..<5 {
                    let angle = time * [0.53, -0.39, 0.72, -0.92, 1.18][i] + Double(i) * 2.4
                    let radius = [0.415, 0.37, 0.335, 0.294, 0.185][i]
                    let tilt = [-0.37, 0.23, -0.16, 0, 0][i]
                    for j in 0..<28 {
                        let a = angle - Double(j) * (i % 2 == 0 ? 0.017 : -0.017)
                        let u = radius * cos(a)
                        let v = radius * sin(a) * (i < 3 ? 0.28 : 0.104)
                        let x = u * cos(tilt) - v * sin(tilt)
                        let y = u * sin(tilt) + v * cos(tilt)
                        if i < 3 && v < 0 && hypot(x,y) < 0.28 { continue }
                        let center = i < 3 ? 0.429 : (i == 3 ? 0.78 : 0.124)
                        let fade = 1 - Double(j) / 28
                        light(0.5 + x, center + y, j == 0 ? 0.012 : 0.004, fade * (0.56 + energy * 0.4))
                    }
                }
                let pulse = 0.5 + 0.5 * sin(time * 2.7)
                light(0.5, 0.76, 0.046 + 0.025 * pulse, 0.45 + energy * 0.45)
                light(0.5, 0.144, 0.025 + 0.015 * pulse, 0.6)
                for i in 0..<3 {
                    let progress = (time * 0.45 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
                    let w = d * (0.26 + progress * 0.54)
                    let rect = CGRect(x: (d-w)/2, y: d*0.78-w*0.055, width: w, height: w*0.11)
                    context.stroke(Path(ellipseIn: rect), with: .color(tint.opacity((1-progress)*0.68)), lineWidth: 1)
                }
            }
        }.blendMode(.plusLighter)
    }
}
