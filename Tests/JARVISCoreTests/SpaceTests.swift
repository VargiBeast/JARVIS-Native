import Foundation
import Metal
import Testing
@testable import JARVISCore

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
    for name in ["spaceCore", "spaceRing", "spaceStar", "spaceArea", "spaceLight"] { #expect(library.makeFunction(name: name) != nil) }
}
