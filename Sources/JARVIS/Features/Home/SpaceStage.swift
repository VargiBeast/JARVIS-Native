import MetalKit
import SwiftUI
import JARVISCore
import JARVISServices

/// The living space behind the deck: core, rings, stars and one world for each part of JARVIS.
struct SpaceStage: View {
    @ObservedObject var model: SpaceModel
    let core: CGRect?
    /// The deck's place in the window, and the window itself.
    let deck: CGRect
    let window: CGSize
    let level: Double
    let busy: Bool
    let failed: Bool
    let showsAreas: Bool
    let unavailable: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geometry in
            if let core, window.width > 1 {
                SpaceSurface(model: model, core: core, size: geometry.size, deck: deck, window: window, level: level, busy: busy, failed: failed,
                             showsAreas: showsAreas, still: reduced, paused: scenePhase == .background, calm: scenePhase != .active, unavailable: unavailable)
                    // The space fills the window behind everything, so no edge shows where the deck begins.
                    .frame(width: window.width, height: window.height)
                    .offset(x: -deck.minX, y: -deck.minY)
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
    let deck: CGRect
    let window: CGSize
    let level: Double
    let busy: Bool
    let failed: Bool
    let showsAreas: Bool
    let still: Bool
    let paused: Bool
    /// Another app is in front, so fewer pictures a second are enough.
    let calm: Bool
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
        context.coordinator.redraw = { [weak view] in if view?.enableSetNeedsDisplay == true { view?.needsDisplay = true } }
        apply(view, context.coordinator)
        return view
    }
    func updateNSView(_ view: MTKView, context: Context) { apply(view, context.coordinator) }

    private func apply(_ view: MTKView, _ renderer: Renderer) {
        model.origin = deck.origin; model.window = window
        model.core = core; model.size = size; model.targetLevel = level; model.busy = busy
        renderer.failed = failed; renderer.still = still; renderer.showsAreas = showsAreas
        // Without motion the picture is drawn only when something changes.
        view.enableSetNeedsDisplay = still
        let yielding = model.graphics.isTraced && model.graphics.yields && busy
        view.preferredFramesPerSecond = calm ? 20 : yielding ? 30 : model.graphics.isTraced ? model.graphics.frameRate : 60
        renderer.yielding = yielding; renderer.frameRate = view.preferredFramesPerSecond
        renderer.fullRate = view.preferredFramesPerSecond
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
        var showsAreas = true
        var yielding = false
        var frameRate = 60
        /// The chosen rate. With nobody at the Mac the space moves slowly enough for half of it.
        var fullRate = 60
        private var warmth = 0.0
        private var painter: SpacePainter?
        private var pace = GraphicsPace()
        /// The lit picture comes up softly once it is compiled.
        private var arrived = 0.0
        private var lastDraw = 0.0
        private var frame = 0
        var ready: Bool { pipelines.count == 4 && queue != nil }

        init(model: SpaceModel) { self.model = model }

        func configure(device: MTLDevice, format: MTLPixelFormat) -> Bool {
            guard let queue = device.makeCommandQueue(),
                  let library = try? device.makeLibrary(source: SpaceShader.source, options: nil),
                  let light = library.makeFunction(name: "spaceLight") else { return false }
            var built: [MTLRenderPipelineState] = []
            for name in ["spaceStar", "spaceCore", "spaceRing", "spaceArea"] {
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
            struct Chip: @unchecked Sendable { let device: MTLDevice }
            let chip = Chip(device: device)
            Task { [weak self] in
                let parts = await Task.detached(priority: .userInitiated) { try? SpacePainter.build(chip.device, format: format) }.value
                // Without it the dots stay, so the space always works.
                if let parts { self?.painter = SpacePainter(parts); self?.redraw?() }
            }
            return true
        }
        var redraw: (() -> Void)?

        private func note(_ seconds: Double) {
            _ = pace.note(seconds, frameRate: frameRate, adaptive: model.graphics.adaptive)
            model.graphicsReport.milliseconds = pace.milliseconds
        }

        private func view(_ width: Double, _ height: Double, scale: Double) -> SpaceView {
            var view = SpaceView()
            view.time = model.time; view.level = model.level; view.work = model.work; view.error = warmth
            view.width = width; view.height = height; view.pixels = scale; view.unit = model.drawnUnit * scale
            view.center = SIMD2((model.center.x + model.origin.x) * scale, (model.center.y + model.origin.y) * scale)
            view.camera = model.motion.camera; view.rings = model.ringAngles; view.ball = model.ball; view.frame = frame
            guard showsAreas else { return view }
            for (index, area) in SpaceCore.allCases.enumerated() where model.shown(area) > 0.02 {
                let gathered = min(1, max(0, model.shown(area) * 1.5 - 0.15))
                view.balls.append(.init(place: model.position(area), radius: max(0.001, SpaceCore.radius * gathered), light: area.light, kind: Double(index), lean: area.lean,
                                        arc: 1, active: 0, spin: model.time * 0.10 + Double(index)))
            }
            for mission in model.missions where model.shown(.missions) > 0.6 {
                guard let place = model.position(mission.id) else { continue }
                let look = MissionLook(mission.status)
                view.balls.append(.init(place: place, radius: 0.10, light: look.light, kind: 6, lean: 0.3, arc: look.arc, active: look.active, spin: model.time * 0.2))
            }
            return view
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            model.step(ProcessInfo.processInfo.systemUptime, still: still)
            warmth += ((failed ? 1 : 0) - warmth) * (still ? 1 : 0.06)
            // Nothing is drawn while other windows cover this one.
            if let window = view.window, !window.occlusionState.contains(.visible) { return }
            guard ready, view.bounds.width > 1, view.bounds.height > 1, let queue, let command = queue.makeCommandBuffer() else { return }
            let scale = Double(view.drawableSize.width / view.bounds.width), now = ProcessInfo.processInfo.systemUptime
            frame += 1
            if frame % 30 == 0, !still {
                let away = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) > 20
                let calm = away && !model.busy && !model.introducing && model.level < 0.02
                let wanted = calm ? min(30, fullRate) : fullRate
                if view.preferredFramesPerSecond != wanted { view.preferredFramesPerSecond = wanted }
            }
            arrived = still ? 1 : min(1, arrived + (painter != nil && model.graphics.isTraced ? min(0.1, now - lastDraw) / 0.9 : 0)); lastDraw = now
            if !model.graphics.isTraced { arrived = 0 }
            var cover = arrived * model.solid
            cover = cover * cover * (3 - 2 * cover)
            var painted = false
            if cover > 0, let painter {
                let settings = model.graphics
                let share = min(2, settings.resolution * pace.share * (yielding ? 0.7 : 1))
                let width = Int((Double(view.drawableSize.width) * share / 8).rounded()) * 8
                let height = Int((Double(width) * Double(view.drawableSize.height / view.drawableSize.width)).rounded())
                painted = painter.paint(self.view(Double(view.drawableSize.width), Double(view.drawableSize.height), scale: scale), settings: settings, width: width, height: height, into: command)
                model.graphicsReport.width = painter.size.width; model.graphicsReport.height = painter.size.height
                command.addCompletedHandler { @Sendable [weak self] done in
                    let seconds = done.gpuEndTime - done.gpuStartTime
                    Task { @MainActor in self?.note(seconds) }
                }
            }
            // Asked for last, so the screen's picture is held as briefly as possible.
            guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable, let encoder = command.makeRenderCommandEncoder(descriptor: pass) else { return }
            defer {
                if painted { painter?.finish(encoder, cover: cover) }
                encoder.endEncoding()
                command.present(drawable)
                command.commit()
            }
            if painted && cover > 0.999 { return }
            let camera = model.motion.camera, rings = model.ringAngles, target = camera.target, ball = model.ball
            func row(_ v: SpaceVector, _ w: Double) -> SIMD4<Float> { SIMD4(Float(v.x), Float(v.y), Float(v.z), Float(w)) }
            func values(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> SIMD4<Float> { SIMD4(Float(a), Float(b), Float(c), Float(d)) }
            var space: [SIMD4<Float>] = [
                values(model.time, model.level, scale, model.work),
                values(Double(view.drawableSize.width) / 2, Double(view.drawableSize.height) / 2, (model.center.x + model.origin.x) * scale, (model.center.y + model.origin.y) * scale),
                values(model.drawnUnit * scale, SpaceCamera.home, camera.distance, warmth),
                row(camera.right, target.x), row(camera.down, target.y), row(camera.forward, target.z),
                values(rings.x, rings.y, rings.z, 1),
                values(ball.size, ball.x, ball.y, 0)]
            encoder.setVertexBytes(&space, length: MemoryLayout<SIMD4<Float>>.stride * space.count, index: 0)
            for (pipeline, count) in zip(pipelines, [SpaceShader.starPoints, SpaceShader.corePoints, SpaceShader.ringPoints]) {
                encoder.setRenderPipelineState(pipeline)
                encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: count)
            }
            if showsAreas {
                encoder.setRenderPipelineState(pipelines[3])
                func draw(_ rows: [SIMD4<Float>], points: Int) {
                    guard !rows.isEmpty else { return }
                    var rows = rows
                    encoder.setVertexBytes(&rows, length: MemoryLayout<SIMD4<Float>>.stride * rows.count, index: 1)
                    encoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: points, instanceCount: rows.count / 3)
                }
                var areas: [SIMD4<Float>] = [], moons: [SIMD4<Float>] = []
                for area in SpaceCore.allCases where model.shown(area) > 0.02 {
                    // On the way out of the main core each one gathers its light, so they never pile up into a white spot.
                    let gathered = min(1, max(0, model.shown(area) * 1.5 - 0.15))
                    areas.append(row(model.position(area), gathered)); areas.append(row(area.light * gathered, 0))
                    areas.append(values(SpaceCore.radius, (1240 * gathered).rounded(), 259, area.lean))
                }
                for mission in model.missions where model.shown(.missions) > 0.6 {
                    guard let place = model.position(mission.id) else { continue }
                    let look = MissionLook(mission.status)
                    moons.append(row(place, look.arc)); moons.append(row(look.light, look.active)); moons.append(values(0.10, 160, 79, 0.3))
                }
                draw(areas, points: SpaceShader.areaPoints)
                draw(moons, points: SpaceShader.moonPoints)
            }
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

/// Names that follow the cores, the content of the one you flew to, and the hand cursor.
struct SpaceOverlay: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    @EnvironmentObject private var intelligence: ApplicationCore
    @EnvironmentObject private var voice: VoiceCoordinator
    @ObservedObject var model: SpaceModel
    @ObservedObject var center: MissionCenter
    @ObservedObject var battery: BatteryLink
    /// Without the 3D space there is nothing to label, but the cores still open.
    let drawn: Bool
    let showsAreas: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if model.focused != nil && drawn {
                    Color.clear.contentShape(Rectangle())
                        .gesture(SpaceLook.drag(model))
                        .accessibilityHidden(true)
                }
                if drawn && showsAreas && model.focused == nil { labels }
                if let area = model.focused {
                    HStack {
                        Spacer(minLength: 0)
                        CoreScreen(area: area)
                            .frame(width: drawn ? SpaceModel.panel(geometry.size.width) : min(980, geometry.size.width - 32))
                            .padding(.vertical, 10).padding(.trailing, 16)
                        if !drawn { Spacer(minLength: 0) }
                    }
                    .id(area)
                    .transition(.opacity)
                }
                if model.handsOn { hands }
            }
        }
        .onReceive(center.$missions) { model.update($0) }
        .animation(reduced ? nil : .easeOut(duration: 0.25), value: model.focused)
    }

    private func status(_ area: SpaceCore) -> (text: String, urgent: Bool) {
        switch area {
        case .today: return ("Mail and calendar", false)
        case .memory: return (!runtime.preferences.observerEnabled ? "Observer is off" : runtime.preferences.rewindEnabled ? "Rewind is on" : "Observer is on", false)
        case .devices: return (battery.current.map { "iPhone \($0.percent)%" } ?? "This Mac", false)
        case .missions:
            let waiting = center.missions.filter { $0.status == .needsApproval || $0.status == .asking }.count
            if waiting > 0 { return (waiting == 1 ? "1 needs you" : "\(waiting) need you", true) }
            let working = center.missions.filter(\.isActive).count
            return (working == 0 ? "Nothing running" : "\(working) running", false)
        case .mind: return (intelligence.configuration.displayName, !intelligence.backendStatus.isConnected)
        case .voice: return (runtime.continuousVoiceActive ? "Live mic is on" : voice.status.phase == .error ? "Needs a look" : "Ready", voice.status.phase == .error)
        }
    }

    private var labels: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduced)) { _ in
            ZStack {
                ForEach(SpaceCore.allCases) { area in
                    if let seen = model.screen(model.position(area)) {
                        let state = status(area), ball = SpaceCore.radius * (model.graphics.isTraced ? 3.3 : 2.5) * model.drawnUnit * seen.scale
                        Button { runtime.sounds.play(.navigate); model.fly(to: area) } label: {
                            VStack(spacing: 1) {
                                Color.clear.frame(width: max(64, ball), height: ball)
                                Text(area.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(CommandPalette.ivory)
                                Text(state.text).font(.system(size: 11)).foregroundStyle(state.urgent ? Color.orange : CommandPalette.muted).lineLimit(1)
                            }
                            .shadow(color: .black.opacity(0.9), radius: 4)
                            .frame(maxWidth: 160)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .onHover { model.hovering = $0 }
                        .opacity(max(0, model.shown(area) * 4 - 3))
                        .position(x: seen.point.x, y: seen.point.y + 17)
                        .zIndex(seen.scale)
                        .help("Go to \(area.title)")
                        .accessibilityLabel("\(area.title). \(state.text)")
                    }
                }
            }
        }
        .onDisappear { model.hovering = false }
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
