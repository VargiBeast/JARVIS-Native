import Foundation
import JARVISCore
import JARVISServices

/// Shared state of the 3D space. The renderer moves it forward; labels read the same positions.
@MainActor
final class SpaceModel: ObservableObject {
    @Published private(set) var focused: SpaceCore?
    @Published private(set) var missions: [Mission] = []
    @Published private(set) var viewMoved = false
    @Published private(set) var handsOn = false
    @Published private(set) var handProblem: String?
    @Published var graphics = GraphicsSettings.load() { didSet { if graphics != oldValue { graphics.save() } } }
    /// What the last picture cost, for the Graphics panel.
    var graphicsReport = (milliseconds: 0.0, width: 0, height: 0)

    private(set) var motion = SpaceMotion()
    private(set) var center = CGPoint.zero
    private(set) var level = 0.0
    private(set) var work = 0.0
    private(set) var cursor: CGPoint?
    /// Uptime at which the intro movie was at zero, so the rings continue from its last frame.
    var movieEpoch = ProcessInfo.processInfo.systemUptime - 60
    /// The deck inside the window. Positions are kept in the deck, the picture covers the whole window.
    var origin = CGPoint.zero
    var window = CGSize.zero
    private(set) var introducing = false
    private var movieTime = 1000.0
    private(set) var drawnUnit = 1.0
    var core = CGRect.zero
    var size = CGSize.zero
    var targetLevel = 0.0
    var busy = false
    var hovering = false
    var onPalm: (() -> Void)?

    private let started = ProcessInfo.processInfo.systemUptime
    private var orbitTime = 0.0
    private var lastStep: Double?
    private var dragged = CGSize.zero
    private let tracker = HandTracker()
    private var gestures = HandGestures()

    /// Pixels on screen for one unit. The movie docks to the same size.
    var unit: Double { max(1, min(core.width, core.height) * SpaceModel.shell / 2) }
    static let shell = 0.50
    var time: Double { (lastStep ?? started) - started }
    var ringAngles: SIMD3<Double> { SpaceRings.angles(movieTime: (lastStep ?? started) - movieEpoch) }

    func update(_ all: [Mission]) {
        let next = SpaceOrbit.visible(all)
        if next != missions { missions = next }
    }
    func position(_ place: SpaceCore) -> SpaceVector {
        let spread = SpaceCore.spread(width: size.width, above: core.midY, below: size.height - core.midY, unit: unit)
        let own = place.position(across: spread.across, down: spread.down, time: orbitTime)
        return introducing ? own * shown(place) : own
    }
    /// 0 while a core is still inside the main one, 1 when it has arrived.
    func shown(_ place: SpaceCore) -> Double {
        introducing ? SpaceIntro.out(SpaceCore.allCases.firstIndex(of: place) ?? 0, movieTime) : 1
    }
    /// The core's ball: size and offset. Only the intro changes it.
    var ball: (size: Double, x: Double, y: Double) { introducing ? SpaceIntro.ball(movieTime) : (1, 0, 0) }
    /// The lit surfaces come up while the movie's core settles into place.
    var solid: Double { introducing ? min(1, max(0, (movieTime - 13.7) / 1.7)) : 1 }
    func beginIntro() { introducing = true; focused = nil; motion.reset() }
    /// Skipping jumps to the moment where the movie lets go, so the end is the same.
    func skipIntro() {
        let now = ProcessInfo.processInfo.systemUptime, resume = SpaceIntro.fadeStart + 0.3
        if introducing && now - movieEpoch < resume { movieEpoch = now - resume }
    }
    func position(_ id: UUID) -> SpaceVector? {
        missions.firstIndex { $0.id == id }.map { SpaceOrbit.moon(index: $0, count: missions.count, time: orbitTime, around: position(.missions)) }
    }
    func screen(_ position: SpaceVector) -> (point: CGPoint, scale: Double)? {
        guard let seen = motion.camera.project(position) else { return nil }
        return (CGPoint(x: center.x + seen.x * drawnUnit, y: center.y + seen.y * drawnUnit), seen.scale)
    }

    func step(_ now: Double, still: Bool) {
        let seconds = min(0.1, max(0, now - (lastStep ?? now)))
        lastStep = now
        if !hovering && !still { orbitTime += seconds }
        if let focused { motion.goal.target = position(focused) }
        motion.step(seconds, instantly: still)
        let goal = focused == nil ? CGPoint(x: core.midX, y: core.midY) : CGPoint(x: (size.width - SpaceModel.panel(size.width)) / 2, y: size.height * 0.5)
        // While nothing is focused the core must sit exactly in its place, also when the window is resized.
        let away = abs(goal.x - center.x) + abs(goal.y - center.y)
        let share = still || center == .zero || focused == nil && away < 1 ? 1 : 1 - exp(-seconds * 7)
        center.x += (goal.x - center.x) * share; center.y += (goal.y - center.y) * share
        drawnUnit = unit
        movieTime = now - movieEpoch
        if introducing {
            let film = SpaceIntro.pose(movieTime, width: window.width, height: window.height), share = SpaceIntro.settled(movieTime)
            let from = CGPoint(x: film.x - origin.x, y: film.y - origin.y)
            center = CGPoint(x: from.x + (core.midX - from.x) * share, y: from.y + (core.midY - from.y) * share)
            drawnUnit = film.unit + (unit - film.unit) * share
            if movieTime >= SpaceIntro.end || still { introducing = false }
        }
        let rising = targetLevel > level
        level += ((still ? 0 : targetLevel) - level) * (1 - exp(-seconds / (rising ? 0.045 : 0.20)))
        work += ((busy ? 1 : 0) - work) * (1 - exp(-seconds * 3))
    }

    /// How much of the window the open core's content takes.
    static func panel(_ width: Double) -> Double { min(820, max(470, width * 0.68)) }

    func fly(to place: SpaceCore) {
        focused = place; hovering = false
        // Leaves the middle of the space in view behind the core.
        motion.goal.yaw = place.place.x < 0 ? -0.3 : 0.3; motion.goal.pitch = -0.08; motion.goal.distance = 2.3
        viewMoved = false
    }
    func leave() { focused = nil; motion.reset(); viewMoved = false }
    func look(x: Double, y: Double) { motion.orbit(x: x, y: y); if focused == nil && !viewMoved { viewMoved = true } }
    func drag(_ translation: CGSize) {
        look(x: (translation.width - dragged.width) * 0.006, y: (translation.height - dragged.height) * 0.005)
        dragged = translation
    }
    func endDrag() { dragged = .zero }
    func zoom(_ factor: Double) {
        guard focused == nil else { return }
        motion.zoom(factor); if !viewMoved { viewMoved = true }
    }

    // MARK: Hands

    func startHands() {
        guard !handsOn else { return }
        handsOn = true; handProblem = nil; gestures = HandGestures()
        tracker.start({ [weak self] in self?.take($0) }, stopped: { [weak self] problem in
            self?.stopHands(); self?.handProblem = problem
        })
    }
    func stopHands() {
        guard handsOn else { return }
        handsOn = false; cursor = nil
        tracker.stop()
    }
    private func take(_ hands: [HandReading]) {
        guard handsOn else { return }
        for event in gestures.update(hands, at: ProcessInfo.processInfo.systemUptime) {
            switch event {
            case .cursor(let place):
                // The middle of the picture covers the whole window, so nobody has to reach.
                cursor = place.map { CGPoint(x: stretch($0.x) * size.width, y: stretch($0.y) * size.height) }
            case .drag(let move): look(x: move.x * 4, y: move.y * 3)
            case .zoom(let factor): zoom(factor)
            case .tap(let place):
                let point = CGPoint(x: stretch(place.x) * size.width, y: stretch(place.y) * size.height)
                if focused == nil, let place = nearest(point) { fly(to: place) }
            case .palm: if focused != nil { leave() } else { onPalm?() }
            }
        }
    }
    private func stretch(_ value: Double) -> Double { min(1, max(0, (value - 0.2) / 0.6)) }
    private func nearest(_ point: CGPoint) -> SpaceCore? {
        var best: (id: SpaceCore, distance: Double)?
        for area in SpaceCore.allCases {
            guard let place = screen(position(area))?.point else { continue }
            let distance = hypot(place.x - point.x, place.y - point.y)
            if distance < min(110, best?.distance ?? 110) { best = (area, distance) }
        }
        return best?.id
    }
}
