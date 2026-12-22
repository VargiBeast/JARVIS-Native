import AppKit
import MetalKit
import SwiftUI
import JARVISCore

/// Full-window procedural burst. Native drawable pixels (including Retina/4K),
/// no prerecorded frames. The GPU computes each mote and radial shutter streak.
struct LaunchParticleBurst: View {
    let startedAt: Double
    let orbDiameter: CGFloat
    @AppStorage("jarvis.particleQuality") private var quality = LaunchParticleQuality.adaptive
    @AppStorage("jarvis.particleTrails") private var trails = true
    @State private var metalFailed = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if metalFailed || MTLCreateSystemDefaultDevice() == nil {
                FallbackBurst(startedAt: startedAt, orbDiameter: orbDiameter, trails: trails)
            } else {
                MetalBurst(startedAt: startedAt, orbDiameter: orbDiameter, quality: quality, trails: trails,
                           paused: reduced || scenePhase != .active,
                           failed: { metalFailed = true })
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private final class TransparentBurstView: MTKView {
    override var isOpaque: Bool { false }
}

private struct MetalBurst: NSViewRepresentable {
    let startedAt: Double
    let orbDiameter: CGFloat
    let quality: LaunchParticleQuality
    let trails: Bool
    let paused: Bool
    let failed: () -> Void

    func makeCoordinator() -> Renderer { Renderer() }

    func makeNSView(context: Context) -> MTKView {
        let device = MTLCreateSystemDefaultDevice()
        let view = TransparentBurstView(frame: .zero, device: device)
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.framebufferOnly = true
        view.autoResizeDrawable = true
        view.enableSetNeedsDisplay = false
        view.preferredFramesPerSecond = max(60, NSScreen.main?.maximumFramesPerSecond ?? 60)
        view.wantsLayer = true
        view.layer?.isOpaque = false
        view.layer?.backgroundColor = NSColor.clear.cgColor
        guard let device, context.coordinator.configure(device: device, format: view.colorPixelFormat) else {
            view.isPaused = true
            Task { @MainActor in failed() }
            return view
        }
        context.coordinator.startedAt = startedAt
        context.coordinator.orbDiameter = orbDiameter
        context.coordinator.quality = quality
        context.coordinator.trails = trails
        view.delegate = context.coordinator
        view.isPaused = paused
        return view
    }

    func updateNSView(_ view: MTKView, context: Context) {
        context.coordinator.startedAt = startedAt
        context.coordinator.orbDiameter = orbDiameter
        context.coordinator.quality = quality
        context.coordinator.trails = trails
        view.isPaused = paused || !context.coordinator.ready
        if let screen = view.window?.screen {
            view.preferredFramesPerSecond = max(60, screen.maximumFramesPerSecond)
        }
    }

    static func dismantleNSView(_ view: MTKView, coordinator: Renderer) {
        view.isPaused = true
        view.delegate = nil
    }

    @MainActor
    final class Renderer: NSObject, @preconcurrency MTKViewDelegate {
        private var queue: MTLCommandQueue?
        private var pipeline: MTLRenderPipelineState?
        private var previous: MTLCommandBuffer?
        private var previousWasBurst = false
        private var particles = LaunchParticleQuality.adaptive.initialCount
        var quality = LaunchParticleQuality.adaptive {
            didSet {
                if quality != oldValue { particles = quality.initialCount; measuredFrames = 0; budgetAverage = 0 }
            }
        }
        var orbDiameter: CGFloat = 0
        var trails = true
        private var measuredFrames = 0
        private var budgetAverage = 0.0
        var startedAt = 0.0
        var ready: Bool { pipeline != nil && queue != nil }

        func configure(device: MTLDevice, format: MTLPixelFormat) -> Bool {
            guard let queue = device.makeCommandQueue(),
                  let library = try? device.makeLibrary(source: Self.shader, options: nil),
                  let vertex = library.makeFunction(name: "burstVertex"),
                  let fragment = library.makeFunction(name: "burstFragment") else { return false }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertex
            descriptor.fragmentFunction = fragment
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = format
            attachment.isBlendingEnabled = true
            attachment.rgbBlendOperation = .add
            attachment.alphaBlendOperation = .add
            attachment.sourceRGBBlendFactor = .one
            attachment.destinationRGBBlendFactor = .one
            attachment.sourceAlphaBlendFactor = .one
            attachment.destinationAlphaBlendFactor = .one
            guard let state = try? device.makeRenderPipelineState(descriptor: descriptor) else { return false }
            pipeline = state; self.queue = queue
            return true
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            let elapsed = ProcessInfo.processInfo.systemUptime - startedAt
            // No queued frames or GPU work after this one-shot effect ends.
            if elapsed > 4.68 && previous != nil && !previousWasBurst { view.isPaused = true; return }
            // One initial transparent frame; no continual empty 4K draws.
            if elapsed < 2.82 && previous != nil { return }
            if let previous {
                guard previous.status == .completed || previous.status == .error else { return }
                if previousWasBurst && previous.status == .completed {
                    let ms = previous.gpuEndTime - previous.gpuStartTime
                    if ms.isFinite && ms > 0 {
                        budgetAverage = measuredFrames == 0 ? ms : 0.78*budgetAverage + 0.22*ms
                        measuredFrames += 1
                        if measuredFrames % 4 == 0 {
                            let budget = 1.0 / Double(max(30, view.preferredFramesPerSecond))
                            if budgetAverage > budget * 0.83 {
                                particles = max(65_536, particles * 3 / 4)
                            } else if budgetAverage < budget * 0.48 {
                                particles = min(quality.ceiling, particles + 65_536)
                            }
                        }
                    }
                }
            }
            guard let queue, let pipeline, let descriptor = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable, let command = queue.makeCommandBuffer(),
                  let encoder = command.makeRenderCommandEncoder(descriptor: descriptor) else { return }
            let visible = elapsed >= 2.82 && elapsed < 4.68
            if visible {
                let pixelWidth = max(1, view.drawableSize.width)
                let pixelHeight = max(1, view.drawableSize.height)
                let scale = max(1, pixelWidth / max(1, view.bounds.width))
                var uniforms = SIMD4<Float>(Float(elapsed), Float(pixelWidth/pixelHeight), Float(scale), Float(particles))
                // Center matches the SwiftUI orb; its actual projected radius in clip space.
                var origin = SIMD4<Float>(Float(orbDiameter * 0.70 / max(1, view.bounds.width)), trails ? 1 : 0, 0, 0)
                encoder.setRenderPipelineState(pipeline)
                encoder.setVertexBytes(&origin, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
                encoder.setVertexBytes(&uniforms, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
                encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: particles)
            }
            encoder.endEncoding()
            command.present(drawable)
            command.commit()
            previous = command
            previousWasBurst = visible
        }

        // Each vertex is a deterministic fragment of the ignition. There is
        // no CPU particle array, texture atlas, or per-particle dispatch.
        private static let shader = """
        #include <metal_stdlib>
        using namespace metal;
        uint hash(uint x) {
            x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15;
            x *= 0x846ca68bu; x ^= x >> 16; return x;
        }
        float random01(uint x) { return float(hash(x) & 0x00ffffffu) / 16777215.0; }
        struct BurstOut {
            float4 position [[position]];
            float size [[point_size]];
            float4 tint;
            float2 direction;
            float shutter;
        };
        vertex BurstOut burstVertex(uint id [[vertex_id]], constant float4 &f [[buffer(0)]], constant float4 &origin [[buffer(1)]]) {
            float start = random01(id*7u+11u)*0.11;
            float age = (f.x-2.82-start)/1.63;
            float u = clamp(age, 0.0, 1.0);
            float theta = random01(id*7u+17u)*6.2831853;
            float2 direction = float2(cos(theta), sin(theta));
            float speed = 0.32 + 1.52*pow(random01(id*7u+29u), 0.63);
            // A projected spherical shell: concentrated at its visible rim, with
            // inner motes too. At birth every particle is inside the actual orb.
            float shellZ = random01(id*7u+53u)*2.0-1.0;
            float birthR = origin.x * sqrt(max(0.0,1.0-shellZ*shellZ));
            float distance = birthR + speed*(1.0-pow(1.0-u, 2.7));
            float drift = (random01(id*7u+37u)-0.5)*0.28*u*u;
            float2 tangent = float2(-direction.y, direction.x);
            float2 xy = direction*distance + tangent*drift;
            xy.y *= f.y;
            float spark = random01(id*7u+41u);
            float shard = step(0.966, spark);
            float shutter = mix(0.24, 0.84, shard)*(1.0-u)*0.9 + 0.07;
            float life = (age >= 0.0 && age <= 1.0)
                ? smoothstep(0.0, 0.025, u)*(1.0-smoothstep(0.56, 1.0, u)) : 0.0;
            float density = min(1.0, sqrt(262144.0/max(1.0, f.w)));
            float3 gold = mix(float3(1.0,0.48,0.13),float3(1.0,0.91,0.68),spark);
            if (spark > 0.966) gold = float3(1.0,0.95,0.82);
            float alpha = life*density*mix(0.043,0.44,shard);
            BurstOut out;
            // Reject dead particles before rasterization, not just in the fragment shader.
            out.position = life > 0.0 ? float4(xy,0,1) : float4(4,4,0,1);
            out.size = max(1.0, f.z*mix(1.0, 5.0, shard)*(1.0-u*0.30));
            out.tint = float4(gold, alpha);
            out.direction = float2(direction.x, -direction.y);
            out.shutter = origin.y > 0.5 ? shutter : 0.0;
            return out;
        }
        fragment float4 burstFragment(BurstOut in [[stage_in]], float2 uv [[point_coord]]) {
            float2 p = uv*2.0-1.0;
            float along = dot(p,in.direction);
            float across = dot(p,float2(-in.direction.y,in.direction.x));
            // Velocity-aligned shutter smear. Crisp center with a short soft tail.
            float tapered = in.shutter > 0.0 ? exp(-7.0*across*across-3.8*along*along/(0.28+in.shutter)) : exp(-8.0*dot(p,p));
            float hot = exp(-13.0*dot(p,p));
            float a = in.tint.a*(0.67*tapered+0.33*hot);
            return float4(in.tint.rgb*a, a);
        }
        """
    }
}

/// A bounded display-paced fallback if Metal is unavailable or shader
/// compilation fails. It preserves the same timing and reduced-motion policy.
private struct FallbackBurst: View {
    let startedAt: Double
    let orbDiameter: CGFloat
    let trails: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        TimelineView(.animation(paused: scenePhase != .active || reduced)) { _ in
            let now = ProcessInfo.processInfo.systemUptime - startedAt
            Canvas(rendersAsynchronously: true) { context, size in
                guard now > 2.82, now < 4.65 else { return }
                let u = min(1, (now-2.82)/1.83)
                let alpha = min(1, u/0.09)*pow(1-u, 1.2)
                let center = CGPoint(x: size.width/2, y: size.height/2)
                let spread = max(size.width, size.height)*0.85*(1-pow(1-u,2.3))
                var dots = Path(), streaks = Path()
                for index in 0..<4096 {
                    let i = Double(index)
                    let a = i*2.399963229728653
                    let speed = 0.18+0.82*(0.5+0.5*sin(i*23.17))
                    let z = sin(i*1.613)
                    let r = orbDiameter*0.35*sqrt(max(0, 1-z*z)) + spread*speed
                    let x = center.x+r*cos(a), y = center.y+r*sin(a)
                    dots.addEllipse(in: CGRect(x: x-0.6, y: y-0.6, width: 1.2, height: 1.2))
                    if trails && index % 27 == 0 {
                        let trail = 5*(1-u)
                        streaks.move(to: CGPoint(x: x-trail*cos(a), y: y-trail*sin(a)))
                        streaks.addLine(to: CGPoint(x: x, y: y))
                    }
                }
                context.fill(dots, with: .color(CommandPalette.gold.opacity(0.58*alpha)))
                context.stroke(streaks, with: .color(CommandPalette.ivory.opacity(alpha)), lineWidth: 0.8)
            }
        }
    }
}
