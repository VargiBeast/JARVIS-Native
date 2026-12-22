import SwiftUI
import JARVISCore

/// The visual field is intentionally procedural, not a picture or an audio
/// simulation. Only actual microphone/playback amplitude affects reactivity.
struct CommandCore: View {
    var level: Float
    var phase: VoicePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let audible = phase == .listening || phase == .speaking
        let amplitude = audible ? Double(VoiceAudio.meter(level)) : 0
        TimelineView(.animation(minimumInterval: phase == .idle ? 1.0 / 15 : 1.0 / 30,
                                 paused: reduceMotion || scenePhase != .active)) { timeline in
            CoreField(time: reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate,
                      amplitude: amplitude, phase: phase, boot: nil)
        }
        .accessibilityHidden(true)
    }
}

/// One drawing surface for the boot and live core. Precomputed, deterministic
/// spherical coordinates, bounded particle count and batched connections.
struct CoreField: View {
    let time: Double
    let amplitude: Double
    let phase: VoicePhase
    let boot: Double?
    static let ice = Color(red: 0.31, green: 0.91, blue: 1)
    static let gold = Color(red: 1, green: 0.69, blue: 0.31)

    private struct Node: Sendable {
        let latitude: Double
        let angle: Double
        let radius: Double
        let spark: Double
    }
    private static let nodes: [Node] = (0..<224).map { index in
        let i = Double(index)
        return Node(latitude: 1 - 2 * (i + 0.5) / 224,
                    angle: i * 2.399963229728653,
                    radius: 0.62 + 0.38 * (0.5 + 0.5 * sin(i * 12.9898)),
                    spark: 0.5 + 0.5 * cos(i * 7.11))
    }

    private var accent: Color {
        switch phase {
        case .error: return .orange
        case .listening: return Color(red: 0.27, green: 1, blue: 0.72)
        case .speaking: return Self.gold
        case .processing, .transcribing, .requestingMicrophone: return Color(red: 0.57, green: 0.70, blue: 1)
        case .idle: return Self.ice
        }
    }

    private func ease(_ x: Double) -> Double {
        let v = min(1, max(0, x))
        return v * v * (3 - 2 * v)
    }

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let d = min(size.width, size.height)
            guard d > 0 else { return }
            let t = time.truncatingRemainder(dividingBy: 10_000)
            let amp = amplitude.isFinite ? min(1, max(0, amplitude)) : 0
            let p = boot ?? 1
            let ringReveal = ease((p - 0.04) / 0.31)
            let assembly = ease((p - 0.58) / 0.34)
            let fieldAlpha = boot == nil ? 1 : assembly
            let flash = boot == nil ? 0 : max(0, 1 - abs(p - 0.72) / 0.10)
            let radius = d * (0.33 + amp * 0.045)
            let ringRadius = d * (0.10 + 0.33 * ringReveal)
            func point(_ r: CGFloat, _ angle: Double) -> CGPoint {
                CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle))
            }
            func disc(_ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: center.x-r, y: center.y-r, width: r*2, height: r*2))
            }

            // Soft energy falloff. The short ignition flare is confined to the core.
            let halo = d * (0.23 + 0.21 * assembly + 0.10 * flash)
            context.fill(disc(halo), with: .radialGradient(
                Gradient(colors: [accent.opacity(0.22 + 0.18 * amp + 0.20 * flash), accent.opacity(0.045), .clear]),
                center: center, startRadius: 0, endRadius: halo))

            // Three broken orbital tracks and a fine instrument scale.
            for track in 0..<3 {
                let r = ringRadius * (0.83 + Double(track) * 0.095)
                for segment in 0..<4 {
                    let start = Double(segment) * .pi / 2 + t * (track == 1 ? -0.09 : 0.07) + Double(track) * 0.44
                    var arc = Path()
                    arc.addArc(center: center, radius: r, startAngle: .radians(start),
                               endAngle: .radians(start + 0.92 + Double(track) * 0.11), clockwise: false)
                    context.stroke(arc, with: .color((track == 1 ? Self.gold : accent).opacity(ringReveal * (track == 1 ? 0.58 : 0.30))),
                                   style: StrokeStyle(lineWidth: track == 1 ? 1.35 : 0.7, lineCap: .round))
                }
            }
            var shortTicks = Path()
            var majorTicks = Path()
            for index in 0..<96 {
                let angle = Double(index) * .pi / 48
                let major = index % 8 == 0
                let a = point(ringRadius - d * (major ? 0.025 : 0.010), angle)
                let b = point(ringRadius, angle)
                if major { majorTicks.move(to: a); majorTicks.addLine(to: b) }
                else { shortTicks.move(to: a); shortTicks.addLine(to: b) }
            }
            context.stroke(shortTicks, with: .color(accent.opacity(0.27 * ringReveal)), lineWidth: 0.65)
            context.stroke(majorTicks, with: .color(Self.gold.opacity(0.75 * ringReveal)), lineWidth: 1.1)

            if fieldAlpha > 0.001 {
                var projected: [(point: CGPoint, depth: Double, spark: Double)] = []
                projected.reserveCapacity(Self.nodes.count)
                for node in Self.nodes {
                    let lat = node.latitude
                    let shell = sqrt(max(0, 1 - lat * lat))
                    let theta = node.angle + t * 0.19
                    let x = shell * cos(theta)
                    let z = shell * sin(theta)
                    let tilt = 0.35 + 0.13 * sin(t * 0.22)
                    let y = lat * cos(tilt) - z * sin(tilt)
                    let depth = lat * sin(tilt) + z * cos(tilt)
                    let wave = 1 + 0.035 * sin(t * 2.1 + node.angle) + amp * 0.07
                    let scale = radius * node.radius * assembly * wave * (0.92 + 0.12 * depth)
                    projected.append((CGPoint(x: center.x + scale * x, y: center.y + scale * y), depth, node.spark))
                }

                var links = Path()
                for i in projected.indices {
                    let a = projected[i]
                    for offset in [8, 13, 21] {
                        let j = i + offset
                        guard j < projected.count else { continue }
                        let b = projected[j]
                        guard a.depth + b.depth > -0.35,
                              hypot(a.point.x - b.point.x, a.point.y - b.point.y) < radius * 0.36 else { continue }
                        links.move(to: a.point); links.addLine(to: b.point)
                    }
                }
                context.stroke(links, with: .color(accent.opacity((0.22 + amp * 0.22) * fieldAlpha)), lineWidth: 0.55)

                for (i, node) in projected.enumerated() {
                    let front = (node.depth + 1) / 2
                    let twinkle = 0.68 + 0.32 * sin(t * 2 + Double(i) * 0.71)
                    let alpha = (0.30 + 0.62 * front) * twinkle * fieldAlpha
                    let r = max(0.7, d * (0.0022 + 0.0027 * node.spark + 0.0015 * amp))
                    let color = i % 7 == 0 ? Self.gold : accent
                    let glow = Path(ellipseIn: CGRect(x: node.point.x-r*2.6, y: node.point.y-r*2.6, width: r*5.2, height: r*5.2))
                    let dot = Path(ellipseIn: CGRect(x: node.point.x-r, y: node.point.y-r, width: r*2, height: r*2))
                    context.fill(glow, with: .color(color.opacity(alpha * 0.13)))
                    context.fill(dot, with: .color(color.opacity(alpha)))
                }
            }

            let light = d * (0.016 + 0.075 * flash + 0.012 * amp)
            context.fill(disc(light * 3.8), with: .radialGradient(
                Gradient(colors: [.white.opacity(0.70), accent.opacity(0.42), .clear]),
                center: center, startRadius: 0, endRadius: light * 3.8))
            context.fill(disc(light), with: .color(.white.opacity(0.92)))
            if phase == .error && boot == nil {
                context.draw(Text("!").font(.system(size: d * 0.12, weight: .bold)).foregroundColor(.orange), at: center)
            }
        }
    }
}
