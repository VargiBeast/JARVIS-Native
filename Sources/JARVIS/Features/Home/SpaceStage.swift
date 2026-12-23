import MetalKit
import SwiftUI
import JARVISCore

/// The living space behind the deck: core, rings, stars and one small world per mission.
struct SpaceStage: View {
    @ObservedObject var model: SpaceModel
    let core: CGRect?
    let level: Double
    let busy: Bool
    let failed: Bool
    let showsMissions: Bool
    let unavailable: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geometry in
            if let core {
                SpaceSurface(model: model, core: core, size: geometry.size, level: level, busy: busy, failed: failed,
                             showsMissions: showsMissions, still: reduced, paused: scenePhase != .active, unavailable: unavailable)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private final class ClearMetalView: MTKView {
    override var isOpaque: Bool { false }
}

private struct SpaceSurface: NSViewRepresentable {
    let model: SpaceModel
    let core: CGRect
    let size: CGSize
    let level: Double
    let busy: Bool
    let failed: Bool
    let showsMissions: Bool
    let still: Bool
    let paused: Bool
    let unavailable: () -> Void

    func makeCoordinator() -> Renderer { Renderer(model: model) }

    func makeNSView(context: Context) -> MTKView {
        let device = MTLCreateSystemDefaultDevice()
        let view = ClearMetalView(frame: .zero, device: device)
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.preferredFramesPerSecond = 60
        view.wantsLayer = true
        view.layer?.isOpaque = false
        guard let device, context.coordinator.configure(device: device, format: view.colorPixelFormat) else {
            view.isPaused = true
            Task { @MainActor in unavailable() }
            return view
        }
        view.delegate = context.coordinator
        apply(view, context.coordinator)
        return view
    }
    func updateNSView(_ view: MTKView, context: Context) { apply(view, context.coordinator) }

    private func apply(_ view: MTKView, _ renderer: Renderer) {
        model.core = core; model.size = size; model.targetLevel = level; model.busy = busy
        renderer.failed = failed; renderer.still = still; renderer.showsMissions = showsMissions
        // Without motion the picture is drawn only when something changes.
        view.enableSetNeedsDisplay = still
        view.isPaused = still || paused || !renderer.ready
        if still { view.needsDisplay = true }
    }
    static func dismantleNSView(_ view: MTKView, coordinator: Renderer) {
        view.isPaused = true
        view.delegate = nil
    }

    @MainActor
    final class Renderer: NSObject, @preconcurrency MTKViewDelegate {
        private let model: SpaceModel
        private var queue: MTLCommandQueue?
        private var pipelines: [MTLRenderPipelineState] = []
        var failed = false
        var still = false
        var showsMissions = true
        private var warmth = 0.0
        var ready: Bool { pipelines.count == 4 && queue != nil }

        init(model: SpaceModel) { self.model = model }

        func configure(device: MTLDevice, format: MTLPixelFormat) -> Bool {
            guard let queue = device.makeCommandQueue(),
                  let library = try? device.makeLibrary(source: SpaceShader.source, options: nil),
                  let light = library.makeFunction(name: "spaceLight") else { return false }
            var built: [MTLRenderPipelineState] = []
            for name in ["spaceStar", "spaceCore", "spaceRing", "spaceMission"] {
                let descriptor = MTLRenderPipelineDescriptor()
                descriptor.vertexFunction = library.makeFunction(name: name)
                descriptor.fragmentFunction = light
                let attachment = descriptor.colorAttachments[0]!
                attachment.pixelFormat = format
                attachment.isBlendingEnabled = true
                attachment.sourceRGBBlendFactor = .one
                attachment.destinationRGBBlendFactor = .one
                attachment.sourceAlphaBlendFactor = .one
                attachment.destinationAlphaBlendFactor = .one
                guard let state = try? device.makeRenderPipelineState(descriptor: descriptor) else { return false }
                built.append(state)
            }
            self.queue = queue; pipelines = built
            return true
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            model.step(ProcessInfo.processInfo.systemUptime, still: still)
            warmth += ((failed ? 1 : 0) - warmth) * (still ? 1 : 0.06)
            guard ready, view.bounds.width > 1, view.bounds.height > 1, let queue, let pass = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable, let command = queue.makeCommandBuffer(),
                  let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
            let scale = Double(view.drawableSize.width / view.bounds.width)
            let camera = model.motion.camera, rings = model.ringAngles, target = camera.target
            func row(_ v: SpaceVector, _ w: Double) -> SIMD4<Float> { SIMD4(Float(v.x), Float(v.y), Float(v.z), Float(w)) }
            func values(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> SIMD4<Float> { SIMD4(Float(a), Float(b), Float(c), Float(d)) }
            var space: [SIMD4<Float>] = [
                values(model.time, model.level, scale, model.work),
                values(Double(view.drawableSize.width) / 2, Double(view.drawableSize.height) / 2, model.center.x * scale, model.center.y * scale),
                values(model.unit * scale, SpaceCamera.home, camera.distance, warmth),
                row(camera.right, target.x), row(camera.down, target.y), row(camera.forward, target.z),
                values(rings.x, rings.y, rings.z, 1)]
            encoder.setVertexBytes(&space, length: MemoryLayout<SIMD4<Float>>.stride * space.count, index: 0)
            for (pipeline, count) in zip(pipelines, [SpaceShader.starPoints, SpaceShader.corePoints, SpaceShader.ringPoints]) {
                encoder.setRenderPipelineState(pipeline)
                encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
            }
            var orbs: [SIMD4<Float>] = []
            if showsMissions {
                for mission in model.missions {
                    guard let place = model.position(mission.id) else { continue }
                    let look = MissionLook(mission.status)
                    orbs.append(row(place, look.arc)); orbs.append(row(look.light, look.active))
                }
            }
            if !orbs.isEmpty {
                encoder.setRenderPipelineState(pipelines[3])
                encoder.setVertexBytes(&orbs, length: MemoryLayout<SIMD4<Float>>.stride * orbs.count, index: 1)
                encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: SpaceShader.missionPoints, instanceCount: orbs.count / 2)
            }
            encoder.endEncoding()
            command.present(drawable)
            command.commit()
        }
    }
}

/// How a mission looks in the space. The ring is closed only when it is finished.
struct MissionLook {
    let light: SpaceVector
    let arc: Double
    let active: Double
    let label: String
    var color: Color { Color(red: light.x, green: light.y, blue: light.z) }

    init(_ status: Mission.Status) {
        switch status {
        case .running: (light, arc, active, label) = (SpaceVector(0.36, 0.76, 1.0), 0.35, 1, "Working")
        case .waiting: (light, arc, active, label) = (SpaceVector(0.42, 0.56, 0.82), 0.15, 0, "Waiting")
        case .proposed: (light, arc, active, label) = (SpaceVector(1.0, 0.86, 0.62), 0, 0, "Ready to start")
        case .needsApproval: (light, arc, active, label) = (SpaceVector(1.0, 0.56, 0.20), 0.6, 0, "Needs your yes")
        case .asking: (light, arc, active, label) = (SpaceVector(1.0, 0.77, 0.35), 0.6, 0, "Has a question")
        case .done: (light, arc, active, label) = (SpaceVector(0.46, 0.92, 0.66), 1, 0, "Done")
        case .failed: (light, arc, active, label) = (SpaceVector(1.0, 0.38, 0.32), 0.5, 0, "Stuck")
        case .stopped: (light, arc, active, label) = (SpaceVector(0.6, 0.6, 0.6), 0, 0, "Stopped")
        }
    }
}

/// Names that follow the missions, the panel for the one you flew into, and the hand cursor.
struct SpaceOverlay: View {
    @ObservedObject var model: SpaceModel
    @ObservedObject var center: MissionCenter
    let showsMissions: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        ZStack {
            if model.focused != nil {
                Color.clear.contentShape(Rectangle())
                    .gesture(SpaceLook.drag(model))
                    .accessibilityHidden(true)
            }
            if showsMissions && model.focused == nil && !model.missions.isEmpty { labels }
            if let id = model.focused, let mission = center.mission(id) { panel(mission) }
            if model.handsOn { hands }
        }
        .onReceive(center.$missions) { model.update($0) }
        .animation(reduced ? nil : .easeOut(duration: 0.25), value: model.focused)
    }

    private var labels: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduced)) { _ in
            ZStack {
                ForEach(model.missions) { mission in
                    if let seen = model.screen(mission.id) {
                        let look = MissionLook(mission.status)
                        Button { model.fly(to: mission.id) } label: {
                            VStack(spacing: 2) {
                                Color.clear.frame(width: 64 * seen.scale, height: 64 * seen.scale)
                                Text(mission.goal).font(.system(size: 11, weight: .medium)).lineLimit(1).frame(maxWidth: 150)
                                    .foregroundStyle(CommandPalette.ivory)
                                Text(look.label).font(.system(size: 10)).foregroundStyle(look.color)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { model.hovering = $0 }
                        .opacity(min(1, 0.45 + 0.55 * seen.scale))
                        .position(x: seen.point.x, y: seen.point.y + 16)
                        .zIndex(seen.scale)
                        .help("Fly to this mission")
                        .accessibilityLabel("Mission: \(mission.goal). \(look.label)")
                    }
                }
            }
        }
        .onDisappear { model.hovering = false }
    }

    private func panel(_ mission: Mission) -> some View {
        HStack {
            Spacer()
            VStack(alignment: .leading, spacing: 12) {
                Button { model.leave() } label: { Label("Back", systemImage: "chevron.left") }
                    .buttonStyle(.plain).foregroundStyle(CommandPalette.gold)
                    .keyboardShortcut(.cancelAction)
                ScrollView { MissionRow(mission: mission, center: center) }
            }
            .frame(width: 380)
            .padding(.vertical, 18).padding(.trailing, 24)
        }
        .transition(.opacity)
    }

    private var hands: some View {
        ZStack(alignment: .bottom) {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
                if let cursor = model.cursor {
                    Circle().stroke(CommandPalette.gold, lineWidth: 2).frame(width: 26, height: 26).position(cursor)
                }
            }
            .allowsHitTesting(false).accessibilityHidden(true)
            HStack(spacing: 10) {
                Image(systemName: "video.fill").foregroundStyle(.green)
                Text("Pinch to pick · pinch and move to look around · two hands to zoom · hold up a palm to go back or quiet JARVIS")
                    .font(.caption).fixedSize(horizontal: false, vertical: true)
                Button("Turn off camera") { model.stopHands() }
            }
            .padding(10)
            .background(CommandPalette.elevated.opacity(0.95), in: RoundedRectangle(cornerRadius: 10))
            .padding(12)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

/// Dragging turns the space.
@MainActor
enum SpaceLook {
    static func drag(_ model: SpaceModel) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { model.drag($0.translation) }
            .onEnded { _ in model.endDrag() }
    }
}
