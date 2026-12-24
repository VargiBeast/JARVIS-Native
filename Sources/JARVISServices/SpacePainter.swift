import Foundation
import Metal
import JARVISCore

/// Everything one picture of the space needs to know. Sizes are in pixels of the picture.
public struct SpaceView: Sendable {
    public struct Ball: Sendable {
        public var place: SpaceVector, radius: Double, light: SpaceVector, kind: Double, lean: Double, arc: Double, active: Double, spin: Double
        public init(place: SpaceVector, radius: Double, light: SpaceVector, kind: Double, lean: Double, arc: Double, active: Double, spin: Double) {
            self.place = place; self.radius = radius; self.light = light; self.kind = kind; self.lean = lean; self.arc = arc; self.active = active; self.spin = spin
        }
    }
    public var time = 0.0, level = 0.0, work = 0.0, error = 0.0
    public var width = 1.0, height = 1.0, center = SIMD2<Double>(0, 0), unit = 100.0, pixels = 2.0
    public var camera = SpaceCamera()
    public var rings = SIMD3<Double>(0, 0, 0)
    public var ball = (size: 1.0, x: 0.0, y: 0.0)
    public var balls: [Ball] = []
    public var frame = 0
    public init() {}

    private func row(_ v: SpaceVector, _ w: Double) -> SIMD4<Float> { SIMD4(Float(v.x), Float(v.y), Float(v.z), Float(w)) }
    private func row(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> SIMD4<Float> { SIMD4(Float(a), Float(b), Float(c), Float(d)) }
    /// The same view at another resolution.
    public func scaled(width newWidth: Int, height newHeight: Int) -> SpaceView {
        var next = self
        let x = Double(newWidth) / width, y = Double(newHeight) / height
        next.width = Double(newWidth); next.height = Double(newHeight); next.center = SIMD2(center.x * x, center.y * y)
        next.unit = unit * y; next.pixels = pixels * y
        return next
    }
    /// For the dots.
    public var dotRows: [SIMD4<Float>] {
        [row(time, level, pixels, work), row(width / 2, height / 2, center.x, center.y), row(unit, SpaceCamera.home, camera.distance, error),
         row(camera.right, camera.target.x), row(camera.down, camera.target.y), row(camera.forward, camera.target.z),
         row(rings.x, rings.y, rings.z, 1), row(ball.size, ball.x, ball.y, 0)]
    }
    /// For the traced picture, in the order SpaceTracer describes.
    public func tracerRows(_ s: GraphicsSettings) -> [SIMD4<Float>] {
        let shown = balls.prefix(SpaceTracer.spheres)
        var rows = [row(time, level, work, error), row(width, height, unit, Double(shown.count)), row(center.x, center.y, camera.distance, SpaceCamera.home),
                    row(camera.right, camera.target.x), row(camera.down, camera.target.y), row(camera.forward, camera.target.z),
                    row(rings.x, rings.y, rings.z, 1), row(ball.size, ball.x, ball.y, 2.75),
                    row(Double(s.reflections), Double(s.beamSteps), s.detail, Double(s.shadows)), row(s.floor, s.light, s.beams, s.nebula),
                    row(s.glow, s.exposure, s.saturation, s.contrast), row(s.lens, s.grain, s.focus, Double(frame % 1024)),
                    row(s.relief, s.sun, pixels, s.smoothing ? 1 : 0)]
        for ball in shown {
            rows.append(row(ball.place, ball.radius)); rows.append(row(ball.light, ball.kind)); rows.append(row(ball.lean, ball.arc, ball.active, ball.spin))
        }
        while rows.count < SpaceTracer.head + SpaceTracer.rows * SpaceTracer.spheres { rows.append(.zero) }
        return rows
    }
}

/// Draws the traced space: scene, light beams, dots, focus, glow and film.
@MainActor
public final class SpacePainter {
    /// Compiling takes a moment, so it happens away from the interface.
    public struct Parts: @unchecked Sendable {
        let device: MTLDevice
        let trace, beams, join, shrink, grow, focus, finish, star, dot: MTLRenderPipelineState
    }
    public struct Failed: Error {}
    private static let deep = MTLPixelFormat.rgba16Float

    public nonisolated static func build(_ device: MTLDevice, format: MTLPixelFormat) throws -> Parts {
        // Exact math, so the check for impossible values is not optimized away.
        let options = MTLCompileOptions()
        if #available(macOS 15.0, *) { options.mathMode = .safe } else { options.fastMathEnabled = false }
        let library = try device.makeLibrary(source: SpaceTracer.source, options: options), dots = try device.makeLibrary(source: SpaceShader.source, options: nil)
        func state(_ library: MTLLibrary, _ vertex: String, _ fragment: String, _ format: MTLPixelFormat, blend: MTLBlendFactor?) throws -> MTLRenderPipelineState {
            guard let vertex = library.makeFunction(name: vertex), let fragment = library.makeFunction(name: fragment) else { throw Failed() }
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = vertex; descriptor.fragmentFunction = fragment
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = format
            if let blend {
                color.isBlendingEnabled = true
                color.sourceRGBBlendFactor = .one; color.sourceAlphaBlendFactor = .one
                color.destinationRGBBlendFactor = blend; color.destinationAlphaBlendFactor = blend
            }
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        let deep = MTLPixelFormat.rgba16Float
        return Parts(device: device,
                     trace: try state(library, "page", "pageTrace", deep, blend: nil), beams: try state(library, "page", "pageBeams", deep, blend: nil),
                     join: try state(library, "page", "pageJoin", deep, blend: nil), shrink: try state(library, "page", "pageShrink", deep, blend: nil),
                     grow: try state(library, "page", "pageGrow", deep, blend: .one), focus: try state(library, "page", "pageFocus", deep, blend: nil),
                     finish: try state(library, "page", "pageFinish", format, blend: .oneMinusSourceAlpha),
                     star: try state(dots, "spaceStar", "spaceDeep", deep, blend: .one), dot: try state(dots, "spaceCore", "spaceDeep", deep, blend: .one))
    }

    private let parts: Parts
    private var scene, air, picture, soft: MTLTexture?
    private var levels: [MTLTexture] = []
    public private(set) var size = (width: 0, height: 0)
    public init(_ parts: Parts) { self.parts = parts }

    private func texture(_ width: Int, _ height: Int) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.deep, width: max(1, width), height: max(1, height), mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]; descriptor.storageMode = .private
        return parts.device.makeTexture(descriptor: descriptor)
    }
    private func prepare(_ width: Int, _ height: Int) -> Bool {
        if size == (width, height), scene != nil { return true }
        scene = texture(width, height); picture = texture(width, height); soft = texture(width, height); air = texture(width / 2, height / 2)
        levels = (1...SpaceTracer.glowLevels).compactMap { texture(width >> $0, height >> $0) }
        size = (width, height)
        return scene != nil && picture != nil && soft != nil && air != nil && levels.count == SpaceTracer.glowLevels
    }

    /// Draws everything except the last step, which goes to the screen with `finish`.
    public func paint(_ view: SpaceView, settings: GraphicsSettings, width: Int, height: Int, into command: MTLCommandBuffer) -> Bool {
        let width = min(8192, max(16, width)), height = min(8192, max(16, height))
        guard prepare(width, height), let scene, let air, let picture, let soft else { return false }
        let view = view.scaled(width: width, height: height), rows = view.tracerRows(settings)
        func pass(_ target: MTLTexture, _ state: MTLRenderPipelineState, _ textures: [MTLTexture], size: SIMD4<Float> = .zero, keep: Bool = false) -> Bool {
            let descriptor = MTLRenderPassDescriptor()
            descriptor.colorAttachments[0].texture = target
            descriptor.colorAttachments[0].loadAction = keep ? .load : .dontCare
            descriptor.colorAttachments[0].storeAction = .store
            guard let encoder = command.makeRenderCommandEncoder(descriptor: descriptor) else { return false }
            Self.page(encoder, state, rows, size, textures)
            encoder.endEncoding()
            return true
        }
        func dots(_ target: MTLTexture, _ state: MTLRenderPipelineState, first: Int, count: Int, gain: Float) -> Bool {
            guard count > 0 else { return true }
            let descriptor = MTLRenderPassDescriptor()
            descriptor.colorAttachments[0].texture = target
            descriptor.colorAttachments[0].loadAction = .load
            descriptor.colorAttachments[0].storeAction = .store
            guard let encoder = command.makeRenderCommandEncoder(descriptor: descriptor) else { return false }
            var space = view.dotRows, gain = SIMD4<Float>(gain, 0, 0, 0)
            encoder.setRenderPipelineState(state)
            encoder.setVertexBytes(&space, length: MemoryLayout<SIMD4<Float>>.stride * space.count, index: 0)
            encoder.setFragmentBytes(&gain, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
            encoder.setFragmentTexture(scene, index: 0)
            encoder.drawPrimitives(type: .point, vertexStart: first, vertexCount: count)
            encoder.endEncoding()
            return true
        }
        guard pass(scene, parts.trace, []), pass(air, parts.beams, [scene]), pass(picture, parts.join, [scene, air]),
              dots(picture, parts.dot, first: 1, count: min(SpaceShader.corePoints * 2, Int(Double(SpaceShader.corePoints) * settings.particles)), gain: 0.33) else { return false }
        var current = picture
        if settings.focus > 0.01 {
            guard pass(soft, parts.focus, [picture, scene]) else { return false }
            current = soft
        }
        guard dots(current, parts.star, first: 0, count: Int(Double(SpaceShader.starPoints) * settings.stars), gain: 1.6) else { return false }
        var from = current
        for (index, level) in levels.enumerated() {
            guard pass(level, parts.shrink, [from], size: SIMD4(1 / Float(from.width), 1 / Float(from.height), index == 0 ? 1 : 0, 0)) else { return false }
            from = level
        }
        for index in stride(from: levels.count - 1, to: 0, by: -1) {
            let small = levels[index]
            guard pass(levels[index - 1], parts.grow, [small], size: SIMD4(1 / Float(small.width), 1 / Float(small.height), 0, 0), keep: true) else { return false }
        }
        last = (current, rows)
        return true
    }
    private var last: (picture: MTLTexture, rows: [SIMD4<Float>])?

    /// `cover` below 1 lets what is already there shine through.
    public func finish(_ encoder: MTLRenderCommandEncoder, cover: Double) {
        guard let last, let glow = levels.first else { return }
        Self.page(encoder, parts.finish, last.rows, SIMD4(0, 0, 0, Float(cover)), [last.picture, glow])
    }

    private static func page(_ encoder: MTLRenderCommandEncoder, _ state: MTLRenderPipelineState, _ rows: [SIMD4<Float>], _ size: SIMD4<Float>, _ textures: [MTLTexture]) {
        var rows = rows, size = size
        encoder.setRenderPipelineState(state)
        encoder.setFragmentBytes(&rows, length: MemoryLayout<SIMD4<Float>>.stride * rows.count, index: 0)
        encoder.setFragmentBytes(&size, length: MemoryLayout<SIMD4<Float>>.stride, index: 1)
        for (index, texture) in textures.enumerated() { encoder.setFragmentTexture(texture, index: index) }
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }
}
