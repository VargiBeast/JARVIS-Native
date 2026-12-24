import Foundation

/// How the space is drawn. A preset fills in every value; moving one slider makes it Custom.
public struct GraphicsSettings: Codable, Equatable, Sendable {
    public enum Preset: String, Codable, CaseIterable, Identifiable, Sendable {
        case classic, low, medium, high, ultra, custom
        public var id: String { rawValue }
        public var title: String { rawValue.capitalized }
        public var detail: String {
            switch self {
            case .classic: "Only glowing dots, as before. Uses almost nothing."
            case .low: "Lit planets and simple shadows."
            case .medium: "Reflections, light beams and all shadows."
            case .high: "Full detail, focus blur and a sharp picture."
            case .ultra: "Everything at its highest. For strong graphics chips."
            case .custom: "Your own mix."
            }
        }
    }

    public var preset: Preset = .high
    // Quality
    /// Share of the screen's own pixels, in each direction.
    public var resolution = 1.0
    public var frameRate = 60
    /// Lowers the resolution when the graphics chip can't keep up.
    public var adaptive = true
    /// Leaves room for a local AI model while it thinks.
    public var yields = true
    public var shadows = 2
    public var reflections = 2
    public var detail = 4.5
    public var smoothing = true
    // Light
    public var light = 1.0
    public var sun = 1.0
    public var beams = 1.0
    public var glow = 1.0
    public var floor = 1.0
    // Scene
    public var nebula = 1.0
    public var stars = 1.0
    public var particles = 0.6
    public var relief = 1.0
    // Camera
    public var focus = 0.5
    public var lens = 0.4
    public var grain = 0.25
    public var exposure = 1.0
    public var contrast = 1.06
    public var saturation = 1.08

    public init() {}
    public init(_ preset: Preset) {
        self.preset = preset
        switch preset {
        case .classic, .high, .custom: break
        case .low: (resolution, shadows, reflections, detail, smoothing) = (0.6, 1, 0, 2.5, true); (beams, focus, lens, grain, particles) = (0, 0, 0.2, 0, 0.3)
        case .medium: (resolution, shadows, reflections, detail) = (0.8, 2, 1, 3.5); (focus, grain, particles) = (0, 0.15, 0.5)
        case .ultra: (resolution, shadows, reflections, detail) = (1.25, 2, 3, 5.5); (focus, particles, stars) = (0.7, 0.9, 1.5)
        }
    }

    /// Saved by an older or newer version, or edited by hand: unknown parts keep their defaults, and nothing leaves its range.
    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) { if let found = try? box.decode(T.self, forKey: key) { value = found } }
        read(.preset, &preset)
        self = GraphicsSettings(preset)
        read(.resolution, &resolution); read(.frameRate, &frameRate); read(.adaptive, &adaptive); read(.yields, &yields)
        read(.shadows, &shadows); read(.reflections, &reflections); read(.detail, &detail); read(.smoothing, &smoothing)
        read(.light, &light); read(.sun, &sun); read(.beams, &beams); read(.glow, &glow); read(.floor, &floor)
        read(.nebula, &nebula); read(.stars, &stars); read(.particles, &particles); read(.relief, &relief)
        read(.focus, &focus); read(.lens, &lens); read(.grain, &grain); read(.exposure, &exposure); read(.contrast, &contrast); read(.saturation, &saturation)
        self = limited
    }

    public var limited: GraphicsSettings {
        func hold(_ value: Double, _ range: ClosedRange<Double>, _ normal: Double) -> Double { value.isFinite ? min(range.upperBound, max(range.lowerBound, value)) : normal }
        var s = self
        s.resolution = hold(resolution, 0.4...1.5, 1); s.detail = hold(detail, 1.5...6, 4.5)
        s.frameRate = Self.frameRates.min { abs($0 - frameRate) < abs($1 - frameRate) } ?? 60
        s.shadows = min(2, max(0, shadows)); s.reflections = min(3, max(0, reflections))
        s.light = hold(light, 0.2...2, 1); s.sun = hold(sun, 0...2, 1); s.beams = hold(beams, 0...2, 1); s.glow = hold(glow, 0...2.5, 1); s.floor = hold(floor, 0...1, 1)
        s.nebula = hold(nebula, 0...2, 1); s.stars = hold(stars, 0...3, 1); s.particles = hold(particles, 0...2, 0.6); s.relief = hold(relief, 0...2, 1)
        s.focus = hold(focus, 0...1.5, 0.5); s.lens = hold(lens, 0...1, 0.4); s.grain = hold(grain, 0...1, 0.25)
        s.exposure = hold(exposure, 0.4...2, 1); s.contrast = hold(contrast, 0.8...1.4, 1.06); s.saturation = hold(saturation, 0...1.6, 1.08)
        return s
    }
    public static let frameRates = [30, 60, 120]
    public var isTraced: Bool { preset != .classic }
    public var beamSteps: Int { beams < 0.01 ? 0 : Int(10 + detail * 4) }

    public static let key = "jarvis.graphics"
    public static func load(_ store: UserDefaults = .standard) -> GraphicsSettings {
        // The screen check picks a preset by name.
        if let name = store.string(forKey: "jarvis.start.graphicsPreset"), let preset = Preset(rawValue: name) { return GraphicsSettings(preset) }
        return store.data(forKey: key).flatMap { try? JSONDecoder().decode(GraphicsSettings.self, from: $0) } ?? GraphicsSettings()
    }
    public func save(_ store: UserDefaults = .standard) { if let data = try? JSONEncoder().encode(limited) { store.set(data, forKey: Self.key) } }
}

/// Keeps the picture smooth: measures how long the graphics chip works on one picture and picks the resolution from that.
public struct GraphicsPace: Equatable, Sendable {
    public private(set) var share = 1.0
    public private(set) var milliseconds = 0.0
    private var count = 0
    private var seen = 0
    public init() {}

    /// True when the resolution should change. Steps are coarse, so the picture does not keep changing size.
    public mutating func note(_ seconds: Double, frameRate: Int, adaptive: Bool) -> Bool {
        guard seconds.isFinite, seconds > 0, seconds < 5 else { return false }
        // The first pictures include getting ready, and one slow picture says little.
        seen += 1
        guard seen > 10 else { return false }
        let now = milliseconds == 0 ? seconds * 1000 : min(seconds * 1000, milliseconds * 2.5)
        milliseconds = milliseconds == 0 ? now : milliseconds + (now - milliseconds) * 0.12
        guard adaptive else { let changed = share != 1; share = 1; return changed }
        count += 1
        let room = 1000 / Double(max(1, frameRate))
        // Slow chips are helped at once, extra room is used carefully.
        if count >= 12, milliseconds > room * 0.70, share > 0.4 { change(to: max(0.4, share * min(0.9, max(0.6, (room * 0.5 / milliseconds).squareRoot())))); return true }
        if count >= 240, milliseconds < room * 0.32, share < 1 { change(to: min(1, share * 1.12)); return true }
        if count >= 40, milliseconds < room * 0.12, share < 1 { change(to: min(1, share * 1.4)); return true }
        return false
    }
    private mutating func change(to next: Double) {
        milliseconds *= (next / share) * (next / share)
        share = next; count = 0
    }
}
