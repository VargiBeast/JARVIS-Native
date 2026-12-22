import SwiftUI
import Foundation
import JARVISCore

/// Warm instrument palette. Cyan remains in the existing chat UI; the deck
/// gets its own restrained champagne/gold scheme.
enum CommandPalette {
    static let background = Color(red: 0.073, green: 0.076, blue: 0.094)
    static let elevated = Color(red: 0.112, green: 0.115, blue: 0.140)
    static let gold = Color(red: 1.00, green: 0.77, blue: 0.35)
    static let ivory = Color(red: 1.00, green: 0.93, blue: 0.76)
    static let muted = Color(red: 0.68, green: 0.66, blue: 0.63)
    static let green = Color(red: 0.50, green: 0.90, blue: 0.73)
    static let divider = Color.white.opacity(0.095)
}

/// Time-based interpolation keeps audio meter samples from producing jumps.
/// Only real captured/played audio controls the envelope.
private struct MeterEnvelope {
    var from = 0.0
    var target = 0.0
    var since = 0.0

    func value(at time: Double) -> Double {
        let elapsed = max(0, time - since)
        return target + (from - target) * exp(-elapsed / (target > from ? 0.045 : 0.20))
    }

    mutating func retarget(_ next: Double, at time: Double) {
        from = value(at: time)
        target = next.isFinite ? min(1, max(0, next)) : 0
        since = time
    }
}

/// Only this small canvas follows the display's animation cadence. The
/// rest of the deck uses normal service updates and a one-second clock.
struct CommandCore: View {
    var level: Float
    var phase: VoicePhase
    var bootStartedAt: Double? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var meter = MeterEnvelope()

    private var target: Double {
        phase == .listening || phase == .speaking ? Double(VoiceAudio.meter(level)) : 0
    }

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || scenePhase != .active)) { _ in
            let now = ProcessInfo.processInfo.systemUptime
            CoreField(time: reduceMotion ? 0 : now,
                      amplitude: reduceMotion ? 0 : meter.value(at: now),
                      phase: phase,
                      bootElapsed: bootStartedAt.map { max(0, now - $0) })
        }
        .onChange(of: target, initial: true) { _, next in
            meter.retarget(next, at: ProcessInfo.processInfo.systemUptime)
        }
        .task {
            // Prime the static nearest-neighbor mesh before ignition. No
            // main-thread geometry search on the first luminous frame.
            _ = await Task.detached(priority: .utility) { CoreMesh.edges.count }.value
        }
        .accessibilityHidden(true)
    }
}

/// Static 3D point cloud and topology. Precomputation is once per process;
/// each display frame only rotates/projects vertices and batches shapes.
private struct CoreNode: Sendable {
    let x: Double
    let y: Double
    let z: Double
    let twinkle: Double
    let size: Double
    let kind: Int
}

private struct CoreEdge: Sendable {
    let a: Int
    let b: Int
}

private enum CoreMesh {
    static let nodes: [CoreNode] = {
        var seed: UInt64 = 0x4A4152564953
        func random() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) & 0xFFFFFF) / Double(0xFFFFFF)
        }
        var result: [CoreNode] = []
        for i in 0..<480 {
            let y = 1 - 2 * (Double(i) + 0.5) / 480
            let angle = Double(i) * 2.399963229728653 + (random() - 0.5) * 0.25
            let shell = sqrt(max(0, 1 - y*y))
            // A volume rather than a hollow wireframe: a dense center with a
            // feathered, irregular outside. The topology never changes.
            let radius = 0.17 + 0.83 * pow(random(), 0.43)
            result.append(.init(x: radius*shell*cos(angle), y: radius*y,
                                z: radius*shell*sin(angle), twinkle: random()*2*Double.pi,
                                size: random(), kind: i % 17 == 0 ? 2 : i % 7 == 0 ? 1 : 0))
        }
        return result
    }()

    static let edges: [CoreEdge] = {
        var output: [CoreEdge] = []
        for i in nodes.indices {
            let a = nodes[i]
            var near: [(index: Int, distance: Double)] = []
            for j in nodes.indices where i != j {
                let b = nodes[j]
                let dx = a.x-b.x, dy = a.y-b.y, dz = a.z-b.z
                let d = dx*dx + dy*dy + dz*dz
                if d < 0.18 { near.append((j, d)) }
            }
            near.sort { $0.distance < $1.distance }
            for neighbor in near.prefix(4) where neighbor.index > i {
                output.append(.init(a: i, b: neighbor.index))
            }
        }
        return output
    }()
}

struct CoreField: View {
    let time: Double
    let amplitude: Double
    let phase: VoicePhase
    let bootElapsed: Double?

    private func smooth(_ start: Double, _ end: Double, _ x: Double) -> Double {
        let v = min(1, max(0, (x-start)/(end-start)))
        return v*v*(3-2*v)
    }

    var body: some View {
        Canvas(opaque: false, colorMode: .nonLinear, rendersAsynchronously: true) { context, size in
            let d = min(size.width, size.height)
            guard d > 2 else { return }
            let center = CGPoint(x: size.width/2, y: size.height/2)
            let elapsed = bootElapsed ?? 6
            let isBoot = bootElapsed != nil
            let t = time
            let amp = amplitude.isFinite ? min(1, max(0, amplitude)) : 0
            let gold = phase == .error ? Color.orange : phase == .listening ?
                Color(red: 0.79, green: 0.93, blue: 0.63) : CommandPalette.gold
            let ivory = CommandPalette.ivory
            let ringAlpha = isBoot ? smooth(0.02, 0.32, elapsed) * (1-smooth(2.82, 3.55, elapsed)) : 0
            let preFormation = smooth(1.91, 2.70, elapsed)
            let dispersal = smooth(2.82, 3.18, elapsed)
            let finalFormation = smooth(3.73, 4.63, elapsed)
            let assembly = isBoot ? max(preFormation*(1-dispersal), finalFormation) : 1
            let formation = isBoot ? (elapsed < 3.5 ? preFormation*(1+0.10*dispersal) : finalFormation) : 1
            let flash = isBoot ? smooth(2.50, 2.91, elapsed) * (1-smooth(2.91, 3.54, elapsed)) : 0
            let radius = d * (0.350 + 0.075*amp)
            let dial = d * (0.344 + 0.076*smooth(0, 0.45, elapsed))
            func point(_ r: CGFloat, _ a: Double) -> CGPoint {
                CGPoint(x: center.x+r*cos(a), y: center.y+r*sin(a))
            }
            func disc(_ p: CGPoint, _ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: p.x-r, y: p.y-r, width: r*2, height: r*2))
            }
            func circle(_ r: CGFloat) -> Path { disc(center, r) }
            func ring(_ r: CGFloat, _ a: Double, _ b: Double) -> Path {
                var path = Path()
                path.addArc(center: center, radius: r, startAngle: .radians(a), endAngle: .radians(b), clockwise: false)
                return path
            }

            // A quiet seed of warm light, a full precision dial, then a
            // perimeter ignition. Rings dissolve instead of popping away.
            if ringAlpha > 0.001 {
                context.stroke(circle(dial*0.91), with: .color(ivory.opacity(ringAlpha*0.92)), lineWidth: 1.25)
                var ticks = Path()
                var innerDots = Path()
                for i in 0..<120 {
                    let a = Double(i)*Double.pi/60
                    let p = point(dial*0.966, a)
                    ticks.addEllipse(in: CGRect(x: p.x-0.53, y: p.y-0.53, width: 1.06, height: 1.06))
                    if i % 2 == 0 {
                        let q = point(dial*0.74, a)
                        innerDots.addEllipse(in: CGRect(x: q.x-0.52, y: q.y-0.52, width: 1.04, height: 1.04))
                    }
                }
                context.fill(ticks, with: .color(gold.opacity(ringAlpha*0.76)))
                context.fill(innerDots, with: .color(ivory.opacity(ringAlpha*0.46)))
                var outer = Path()
                for i in 0..<4 {
                    let a = Double(i)*Double.pi/2 + elapsed*0.18 + 0.32
                    outer.addPath(ring(dial*1.038, a, a+0.46))
                }
                context.stroke(outer, with: .color(gold.opacity(ringAlpha*0.90)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
                let ignition = smooth(2.10, 2.83, elapsed)
                if ignition > 0 {
                    let a = -Double.pi/2 + ignition*Double.pi*2.4
                    let p = point(dial*0.91, a)
                    let glowRadius = d*0.036
                    context.fill(disc(p, glowRadius), with: .radialGradient(
                        Gradient(colors: [ivory.opacity(ringAlpha), gold.opacity(ringAlpha*0.55), .clear]),
                        center: p, startRadius: 0, endRadius: glowRadius))
                    context.fill(disc(p, 2.1), with: .color(ivory.opacity(ringAlpha)))
                }
            }

            // Feathered corona behind the network; no flat opaque sphere.
            let halo = d * (0.20 + 0.22*assembly + 0.11*flash)
            context.fill(circle(halo), with: .radialGradient(
                Gradient(colors: [gold.opacity(0.10 + 0.17*assembly + 0.34*flash + amp*0.12),
                                  gold.opacity(0.045 + 0.07*flash), .clear]),
                center: center, startRadius: 0, endRadius: halo))

            if assembly > 0.001 {
                let rotation = t * 0.23
                let cy = cos(rotation), sy = sin(rotation)
                let tilt = 0.25 + 0.10*sin(t*0.35)
                let cx = cos(tilt), sx = sin(tilt)
                let breath = 1 + 0.019*sin(t*2.0) + amp*0.13
                // Uniform pose across the boot and deck, with a short
                // overshoot during ignition instead of a restarted orbit.
                let extent = radius * formation * breath * (1 + 0.06*flash)
                var points: [CGPoint] = []
                var depths: [Double] = []
                points.reserveCapacity(CoreMesh.nodes.count)
                depths.reserveCapacity(CoreMesh.nodes.count)
                for n in CoreMesh.nodes {
                    let x = n.x*cy + n.z*sy
                    let z = n.z*cy - n.x*sy
                    let y = n.y*cx - z*sx
                    let depth = n.y*sx + z*cx
                    let perspective = 1/(1.11-depth*0.22)
                    // Actual audio energy drives a traveling spherical surface wave.
                    let voiceWave = amp * 0.085 * sin(t*8.0 - n.y*7.0 + n.twinkle*0.38)
                    let ripple = 1 + 0.020*sin(t*2.4+n.twinkle) + voiceWave
                    points.append(CGPoint(x: center.x+extent*x*perspective*ripple,
                                          y: center.y+extent*y*perspective*ripple))
                    depths.append(depth)
                }

                // Bounded, batched strokes: no per-edge view allocation,
                // no dynamic neighbor search, and no unbounded trails.
                var farLinks = Path(), nearLinks = Path()
                for edge in CoreMesh.edges {
                    if depths[edge.a]+depths[edge.b] > 0 {
                        nearLinks.move(to: points[edge.a]); nearLinks.addLine(to: points[edge.b])
                    } else {
                        farLinks.move(to: points[edge.a]); farLinks.addLine(to: points[edge.b])
                    }
                }
                context.stroke(farLinks, with: .color(gold.opacity(0.13*assembly)), lineWidth: 0.46)
                context.stroke(nearLinks, with: .color(gold.opacity((0.36+amp*0.12)*assembly)), lineWidth: 0.65)

                var goldDim = Path(), goldBright = Path(), whiteHot = Path()
                var green = Path(), copper = Path(), bloom = Path()
                for i in CoreMesh.nodes.indices {
                    let n = CoreMesh.nodes[i]
                    let front = (depths[i]+1)*0.5
                    let twinkle = 0.72+0.28*sin(t*2.8+n.twinkle)
                    let dotRadius = max(0.56, d*(0.0016+n.size*0.0018+front*0.00055+amp*0.0015))
                    let shape = disc(points[i], dotRadius)
                    if n.kind == 2 { green.addPath(shape) }
                    else if n.kind == 1 { copper.addPath(shape) }
                    else if front*twinkle > 0.43 { goldBright.addPath(shape); bloom.addPath(disc(points[i], dotRadius*2.0)) }
                    else { goldDim.addPath(shape) }
                    if n.size > 0.86 && front > 0.50 {
                        whiteHot.addPath(disc(points[i], dotRadius*0.52))
                    }
                }
                var soft = context
                soft.addFilter(.blur(radius: 2.4))
                soft.fill(bloom, with: .color(gold.opacity(0.38*assembly)))
                context.fill(goldDim, with: .color(gold.opacity(0.51*assembly)))
                context.fill(copper, with: .color(Color(red: 1, green: 0.45, blue: 0.21).opacity(0.65*assembly)))
                context.fill(green, with: .color(CommandPalette.green.opacity(0.63*assembly)))
                context.fill(goldBright, with: .color(ivory.opacity(0.94*assembly)))
                context.fill(whiteHot, with: .color(.white.opacity(0.85*assembly)))
            }

            if !isBoot && amp > 0.025 && (phase == .listening || phase == .speaking) {
                for i in 0..<2 {
                    let wave = (t*0.72 + Double(i)*0.5).truncatingRemainder(dividingBy: 1)
                    let r = d*(0.24 + 0.21*wave + amp*0.025)
                    let visibility = sin(Double.pi*wave)*amp
                    context.stroke(circle(r), with: .color(gold.opacity(visibility*0.19)), lineWidth: 0.7)
                }
            }

            // A tight white-hot kernel with amber falloff. The flash is
            // localized and happens only once, with continuous easing.
            let seed = d*(0.008 + 0.016*assembly + 0.084*flash + 0.018*amp)
            let glow = max(4, seed*4.5)
            context.fill(circle(glow), with: .radialGradient(
                Gradient(colors: [.white.opacity(0.98), ivory.opacity(0.86),
                                  gold.opacity(0.32), .clear]),
                center: center, startRadius: 0, endRadius: glow))
            context.fill(circle(seed), with: .color(ivory.opacity(0.90)))
            if phase == .error && !isBoot {
                context.draw(Text("!").font(.system(size: d*0.10, weight: .semibold)).foregroundColor(.orange), at: center)
            }
        }
    }
}
