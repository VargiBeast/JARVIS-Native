import Foundation
import Metal
import Testing
@testable import JARVISCore
@testable import JARVISServices

@Test func theCoreStaysWhereTheIntroLeftIt() throws {
    let camera = SpaceCamera()
    let center = try #require(camera.project(.zero)), side = try #require(camera.project(SpaceVector(1, 0, 0))), below = try #require(camera.project(SpaceVector(0, 1, 0)))
    #expect(center.x == 0 && center.y == 0 && center.scale == 1)
    #expect(abs(side.x - 1) < 1e-9 && abs(below.y - 1) < 1e-9)
    #expect(camera.project(SpaceVector(0, 0, -7)) == nil)
    // Measured in the movie, 13.4 seconds in.
    let angles = SpaceRings.angles(movieTime: 13.4)
    #expect(abs(angles.x - 26.5 * .pi / 180) < 1e-9 && abs(angles.y + 38.25 * .pi / 180) < 1e-9)
}

@Test func theIntroHandsOverWithoutAJump() {
    let first = SpaceIntro.pose(13.4, width: 1100, height: 710)
    #expect(abs(first.unit - 0.2232 * 710 / 1.955) < 0.01 && abs(first.y - (355 + (0.4567 - 0.5) * 710)) < 0.01)
    // Everything that moves does so in small steps from frame to frame.
    var time = 12.6
    while time < 17 {
        let now = SpaceRings.angles(movieTime: time), next = SpaceRings.angles(movieTime: time + 1.0 / 60)
        for index in 0..<3 {
            let step = abs(atan2(sin(next[index] - now[index]), cos(next[index] - now[index])))
            #expect(step < 0.045, "ring \(index) at \(time)")
        }
        #expect(abs(SpaceIntro.settled(time + 1.0 / 60) - SpaceIntro.settled(time)) < 0.025)
        time += 1.0 / 60
    }
    // The movie is gone before anything leaves its place, and all is at rest at the end.
    #expect(SpaceIntro.settled(SpaceIntro.fadeStart) == 0 && SpaceIntro.out(0, SpaceIntro.fadeStart + SpaceIntro.fadeLength) == 0)
    #expect(SpaceIntro.ball(SpaceIntro.end).size == 1 && SpaceIntro.ball(SpaceIntro.end).x == 0)
    #expect(SpaceIntro.settled(SpaceIntro.end) == 1 && SpaceIntro.out(5, SpaceIntro.end) == 1)
}

@Test func theCameraFliesToAMissionAndBack() throws {
    var motion = SpaceMotion()
    motion.orbit(x: 9, y: -9)
    #expect(motion.goal.yaw == 1.35 && motion.goal.pitch == -0.8)
    let place = SpaceOrbit.moon(index: 1, count: 3, time: 4, around: SpaceCore.missions.place)
    motion.goal.target = place; motion.goal.distance = 2.4
    for _ in 0..<240 { motion.step(1.0 / 60) }
    let seen = try #require(motion.camera.project(place))
    #expect(abs(seen.x) < 0.01 && abs(seen.y) < 0.01 && seen.scale > 2.3)
    motion.reset(); motion.step(0, instantly: true)
    #expect(motion.camera == SpaceCamera())
}

@Test func everyCoreFitsTheWindowAndKeepsItsDistance() throws {
    // Small, normal and full screen windows.
    for (width, height) in [(760.0, 430.0), (1100, 510), (1920, 900)] {
        let unit = min(380, max(140, height - 150)) * 0.25, middle = height * 0.45
        let spread = SpaceCore.spread(width: width, above: middle, below: height - middle, unit: unit)
        var seen: [(x: Double, y: Double)] = []
        for core in SpaceCore.allCases {
            let point = try #require(SpaceCamera().project(core.position(across: spread.across, down: spread.down, time: 0)))
            let x = width / 2 + point.x * unit, y = middle + point.y * unit
            #expect(x > 40 && x < width - 40 && y > 20 && y < height - 20, "\(core) at \(x), \(y) in \(width)x\(height)")
            for other in seen { #expect(hypot(x - other.x, y - other.y) > 70) }
            seen.append((x, y))
        }
    }
}

@Test func missionsThatNeedYouAreAlwaysShown() {
    let now = Date()
    func mission(_ goal: String, _ status: Mission.Status, age: Double) -> Mission {
        Mission(goal: goal, plan: "", state: AgentRunState(request: goal, prompt: ""), status: status, now: now.addingTimeInterval(-age))
    }
    var all = (0..<8).map { mission("run \($0)", .running, age: Double($0)) }
    all.append(mission("ask", .needsApproval, age: 9000))
    all.append(mission("old", .done, age: 200_000))
    let shown = SpaceOrbit.visible(all, now: now).map(\.goal)
    #expect(shown.count == SpaceOrbit.limit && shown.contains("ask") && !shown.contains("old"))
}

private func hand(_ x: Double, _ y: Double, gap: Double, fingers: Int = 0) -> HandReading {
    HandReading(thumb: SIMD2(x - gap * 0.05, y), index: SIMD2(x + gap * 0.05, y), wrist: SIMD2(x, y + 0.2), knuckle: SIMD2(x, y + 0.1), openFingers: fingers)
}

@Test func handsClickDragZoomAndStop() {
    var hands = HandGestures()
    _ = hands.update([hand(0.5, 0.5, gap: 1)], at: 0)
    _ = hands.update([hand(0.5, 0.5, gap: 0.1)], at: 0.1)
    let click = hands.update([hand(0.5, 0.5, gap: 1)], at: 0.3)
    #expect(click.contains { if case .tap = $0 { true } else { false } })

    _ = hands.update([hand(0.5, 0.5, gap: 0.1)], at: 1)
    var dragged = 0.0
    for step in 1...10 {
        for case .drag(let move) in hands.update([hand(0.5 + Double(step) * 0.02, 0.5, gap: 0.1)], at: 1 + Double(step) * 0.05) { dragged += move.x }
    }
    let end = hands.update([hand(0.7, 0.5, gap: 1)], at: 1.6)
    #expect(dragged > 0.1 && !end.contains { if case .tap = $0 { true } else { false } })

    _ = hands.update([hand(0.4, 0.5, gap: 0.1), hand(0.6, 0.5, gap: 0.1)], at: 2)
    let zoom = hands.update([hand(0.38, 0.5, gap: 0.1), hand(0.62, 0.5, gap: 0.1)], at: 2.05)
    #expect(zoom.contains { if case .zoom(let factor) = $0 { factor > 1.1 } else { false } })

    hands = HandGestures()
    var palms = 0
    for step in 0..<40 { palms += hands.update([hand(0.5, 0.5, gap: 1, fingers: 4)], at: 3 + Double(step) * 0.05).filter { $0 == .palm }.count }
    #expect(palms == 1)
    var gone: [HandEvent] = []
    for step in 0..<6 { gone += hands.update([], at: 6 + Double(step) * 0.05) }
    #expect(gone == [.cursor(nil)])
}

@Test func theSpaceShaderCompiles() throws {
    guard let device = MTLCreateSystemDefaultDevice() else { return }
    let library = try device.makeLibrary(source: SpaceShader.source, options: nil)
    for name in ["spaceCore", "spaceRing", "spaceStar", "spaceArea", "spaceLight", "spaceDeep"] { #expect(library.makeFunction(name: name) != nil) }
}

@Test func graphicsStayInRangeAndSurviveOldFiles() throws {
    let odd = Data(#"{"preset":"ultra","glow":99,"frameRate":75,"shadows":-4,"nebula":"much","future":1}"#.utf8)
    let read = try JSONDecoder().decode(GraphicsSettings.self, from: odd)
    #expect(read.preset == .ultra && read.glow == 2.5 && read.shadows == 0 && read.nebula == 1 && read.frameRate == 60)
    for preset in GraphicsSettings.Preset.allCases {
        let settings = GraphicsSettings(preset)
        #expect(settings.limited == settings)
        #expect(try JSONDecoder().decode(GraphicsSettings.self, from: JSONEncoder().encode(settings)) == settings)
    }
}

@Test func slowChipsGetASmallerPictureAndSettle() {
    var pace = GraphicsPace()
    // 40 ms at full size, much more than there is room for at 60 pictures a second
    for _ in 0..<600 { _ = pace.note(0.040 * pace.share * pace.share, frameRate: 60, adaptive: true) }
    #expect(pace.share < 0.6 && pace.milliseconds < 1000.0 / 60)
    let settled = pace.share
    var changes = 0
    for _ in 0..<2000 { if pace.note(0.040 * pace.share * pace.share, frameRate: 60, adaptive: true) { changes += 1 } }
    #expect(changes < 8, "\(settled) \(pace.share)")
    var fast = GraphicsPace()
    for _ in 0..<5 { let changed = fast.note(1.2, frameRate: 60, adaptive: true); #expect(!changed) }
    for _ in 0..<600 { let changed = fast.note(0.004, frameRate: 60, adaptive: true); #expect(!changed) }
    #expect(fast.share == 1)
}

/// Draws real pictures and checks that light, shadow and planets are where they belong.
@MainActor @Test func theTracedSpaceIsDrawn() throws {
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return }
    let painter = SpacePainter(try SpacePainter.build(device, format: .bgra8Unorm))
    let width = 640, height = 360
    var view = SpaceView()
    view.time = 20; view.width = Double(width); view.height = Double(height); view.unit = 42.5; view.center = SIMD2(320, 165.6); view.pixels = 1
    for (index, core) in SpaceCore.allCases.enumerated() {
        view.balls.append(.init(place: SpaceVector(core.place.x * 1.1, core.place.y * 1.05, core.place.z), radius: SpaceCore.radius, light: core.light, kind: Double(index), lean: core.lean, arc: 1, active: 0, spin: 2 + Double(index)))
    }
    let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
    descriptor.usage = [.renderTarget, .shaderRead]; descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
    let target = try #require(device.makeTexture(descriptor: descriptor))
    for preset in [GraphicsSettings.Preset.low, .medium, .high, .ultra] {
        let command = try #require(queue.makeCommandBuffer())
        #expect(painter.paint(view, settings: GraphicsSettings(preset), width: width, height: height, into: command))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
        let encoder = try #require(command.makeRenderCommandEncoder(descriptor: pass))
        painter.finish(encoder, cover: 1); encoder.endEncoding()
        if target.storageMode == .managed { let copy = try #require(command.makeBlitCommandEncoder()); copy.synchronize(resource: target); copy.endEncoding() }
        command.commit(); command.waitUntilCompleted()
        #expect(command.error == nil)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        /// Average red, green and blue around a place.
        func color(_ x: Int, _ y: Int, _ r: Int = 6) -> SIMD3<Double> {
            var sum = SIMD3<Double>.zero
            for row in (y - r)...(y + r) { for column in (x - r)...(x + r) { let i = (row * width + column) * 4; sum += SIMD3(Double(bytes[i + 2]), Double(bytes[i + 1]), Double(bytes[i])) } }
            return sum / Double((2 * r + 1) * (2 * r + 1))
        }
        func place(_ core: SpaceCore) -> (Int, Int) {
            let seen = view.camera.project(SpaceVector(core.place.x * 1.1, core.place.y * 1.05, core.place.z))!
            return (Int(320 + seen.x * 42.5), Int(165.6 + seen.y * 42.5))
        }
        let middle = color(320, 165), sky = color(30, 30), (mx, my) = place(.memory), memory = color(mx, my), (vx, vy) = place(.voice), voice = color(vx, vy)
        #expect(middle.x > 200 && middle.y > 150, "\(preset): \(middle)")
        #expect(sky.x + sky.y + sky.z < 200 && sky.x + sky.y + sky.z > 6, "\(preset): \(sky)")
        #expect(memory.z > memory.y + 25 && memory.z > 90, "\(preset): \(memory)")
        #expect(voice.x + voice.y + voice.z > 300, "\(preset): \(voice)")
        #expect(stride(from: 3, to: bytes.count, by: 4).allSatisfy { bytes[$0] == 255 })
        print("space \(preset.rawValue): \(String(format: "%.1f", (command.gpuEndTime - command.gpuStartTime) * 1000)) ms on \(device.name); middle \(middle), sky \(sky), memory \(memory), voice \(voice)")
        for y in 0..<9 { print((0..<16).map { x in let c = color(20 + x * 40, 20 + y * 40, 16); return String(format: "%3.0f", (c.x + c.y + c.z) / 3) }.joined(separator: " ")) }
    }
}
