import Foundation

public typealias SpaceVector = SIMD3<Double>

/// Where the viewer is. One unit is the radius of the core.
public struct SpaceCamera: Equatable, Sendable {
    /// At this distance one unit fills exactly the core's on-screen radius.
    public static let home = 6.0
    public var yaw = 0.0
    public var pitch = 0.0
    public var distance = SpaceCamera.home
    public var target = SpaceVector.zero
    public init() {}

    public var right: SpaceVector { SpaceVector(cos(yaw), 0, -sin(yaw)) }
    /// Points from the viewer into the scene.
    public var forward: SpaceVector { SpaceVector(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) }
    /// Screen coordinates grow downward.
    public var down: SpaceVector { SpaceVector(-sin(yaw) * sin(pitch), cos(pitch), -cos(yaw) * sin(pitch)) }

    /// Position relative to the screen center, in units of the core's radius at home. Nil behind the viewer.
    public func project(_ point: SpaceVector) -> (x: Double, y: Double, scale: Double)? {
        let offset = point - target
        let depth = Self.dot(offset, forward) + distance
        guard depth > 0.2 else { return nil }
        let scale = Self.home / depth
        return (Self.dot(offset, right) * scale, Self.dot(offset, down) * scale, scale)
    }
    static func dot(_ a: SpaceVector, _ b: SpaceVector) -> Double { a.x * b.x + a.y * b.y + a.z * b.z }
}

/// Moves the camera smoothly toward where it should be.
public struct SpaceMotion: Equatable, Sendable {
    public private(set) var camera = SpaceCamera()
    public var goal = SpaceCamera()
    public init() {}

    public mutating func orbit(x: Double, y: Double) {
        guard x.isFinite, y.isFinite else { return }
        goal.yaw = min(1.35, max(-1.35, goal.yaw + x))
        goal.pitch = min(0.8, max(-0.8, goal.pitch + y))
    }
    public mutating func zoom(_ factor: Double) {
        guard factor.isFinite, factor > 0 else { return }
        goal.distance = min(14, max(3.2, goal.distance / factor))
    }
    public mutating func reset() { goal = SpaceCamera() }
    public mutating func step(_ seconds: Double, instantly: Bool = false) {
        if instantly { camera = goal; return }
        let share = 1 - exp(-max(0, min(0.1, seconds)) * 5.5)
        camera.yaw += (goal.yaw - camera.yaw) * share
        camera.pitch += (goal.pitch - camera.pitch) * share
        camera.distance += (goal.distance - camera.distance) * share
        camera.target += (goal.target - camera.target) * share
    }
}

/// The places in the space. Each holds one part of JARVIS, together with its settings.
public enum SpaceCore: String, CaseIterable, Identifiable, Sendable {
    case today, memory, devices, missions, mind, voice
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    public var icon: String {
        switch self {
        case .today: "sun.max"
        case .memory: "clock.arrow.circlepath"
        case .devices: "laptopcomputer.and.iphone"
        case .missions: "scope"
        case .mind: "brain"
        case .voice: "waveform"
        }
    }
    /// Always in the same spot, so the way there can be learned.
    public var place: SpaceVector {
        switch self {
        case .today: SpaceVector(-3.3, -1.35, 0.4)
        case .memory: SpaceVector(-4.4, 0.25, -0.3)
        case .devices: SpaceVector(-3.2, 1.85, 0.5)
        case .missions: SpaceVector(3.3, -1.35, 0.4)
        case .mind: SpaceVector(4.4, 0.25, -0.3)
        case .voice: SpaceVector(3.2, 1.85, 0.5)
        }
    }
    public var light: SpaceVector {
        switch self {
        case .today: SpaceVector(1.0, 0.80, 0.40)
        case .memory: SpaceVector(0.68, 0.56, 1.0)
        case .devices: SpaceVector(0.46, 0.92, 0.72)
        case .missions: SpaceVector(0.36, 0.72, 1.0)
        case .mind: SpaceVector(1.0, 0.55, 0.40)
        case .voice: SpaceVector(1.0, 0.92, 0.78)
        }
    }
    /// How far the ring leans, in radians.
    public var lean: Double {
        switch self { case .today: 1.15; case .memory: 0.5; case .devices: 1.35; case .missions: 0.9; case .mind: 1.25; case .voice: 0.25 }
    }
    public static let radius = 0.42

    /// Wide windows spread the cores out, narrow ones bring them closer.
    public func position(across: Double, down: Double, time: Double) -> SpaceVector {
        let float = 0.05 * sin(time * 0.5 + place.x * 1.7 + place.y)
        return SpaceVector(place.x * across, place.y * down + float, place.z)
    }
    public static func spread(width: Double, above: Double, below: Double, unit: Double) -> (across: Double, down: Double) {
        guard unit > 0 else { return (1, 1) }
        let edge = max(85, unit * 0.72 + 14)
        let across = (width / 2 - edge) / unit / 4.64, down = (min(above, below) - 78) / unit / 1.85
        return (min(1.4, max(0.5, across)), min(1.15, max(0.55, down)))
    }
}

/// Missions are moons of the Missions core.
public enum SpaceOrbit {
    public static let limit = 6
    public static func moon(index: Int, count: Int, time: Double, around center: SpaceVector) -> SpaceVector {
        let angle = Double(index) / Double(max(1, count)) * 2 * .pi + time * 0.22
        let radius = 0.86
        return center + SpaceVector(radius * cos(angle), radius * sin(angle) * 0.42, radius * sin(angle) * 0.7)
    }

    /// Missions that need the user first, then running ones, then recent results.
    public static func visible(_ missions: [Mission], now: Date = .now) -> [Mission] {
        func rank(_ mission: Mission) -> Int {
            switch mission.status {
            case .needsApproval, .asking: return 0
            case .running: return 1
            case .waiting, .proposed: return 2
            case .done, .failed, .stopped: return 3
            }
        }
        let shown = missions.filter { !$0.isFinished || ($0.status != .stopped && now.timeIntervalSince($0.updatedAt) < 86_400) }
        let chosen = shown.sorted { left, right in
            let a = rank(left), b = rank(right)
            return a == b ? left.updatedAt > right.updatedAt : a < b
        }.prefix(limit)
        // Places stay put when a status changes.
        return chosen.sorted { left, right in left.createdAt == right.createdAt ? left.id.uuidString < right.id.uuidString : left.createdAt < right.createdAt }
    }
}

/// How the intro movie becomes the interface. The numbers are measured in the movie, five times a second,
/// so the live core lies exactly on top of the filmed one while they change places.
public enum SpaceIntro {
    static let start = 12.6, step = 0.2
    /// Outer dial, as a share of the movie's height.
    static let dial = [0.2562, 0.2502, 0.2418, 0.2329, 0.2232, 0.2130, 0.2033, 0.1945, 0.1864, 0.1801, 0.1765, 0.1751]
    static let across = [0.0028, 0.0037, 0.0051, 0.0056, 0.0060, 0.0060, 0.0056, 0.0056, 0.0051, 0.0042, 0.0037, 0.0028]
    static let down = [0.4240, 0.4301, 0.4380, 0.4468, 0.4567, 0.4672, 0.4771, 0.4857, 0.4933, 0.4999, 0.5043, 0.5060]

    /// The filmed ball is larger than the live one and lies a little up and to the left of its rings.
    static let ball = [1.189, 1.173, 1.156, 1.131, 1.106, 1.079, 1.058, 1.017, 0.997, 0.981, 0.961, 0.958]
    /// Size of the ball and its offset in units.
    public static func ball(_ time: Double) -> (size: Double, x: Double, y: Double) {
        let left = 1 - settled(time)
        return (1 + (value(ball, at: time) - 1) * left, -0.052 * left, -0.035 * left)
    }

    /// The movie fades between these times.
    public static let fadeStart = 13.0, fadeLength = 0.6
    /// Header and message field start to appear.
    public static let chrome = 14.0
    public static let end = 16.0

    static func value(_ table: [Double], at time: Double) -> Double {
        let place = min(Double(table.count - 1), max(0, (time - start) / step)), index = min(table.count - 2, Int(place))
        return table[index] + (table[index + 1] - table[index]) * (place - Double(index))
    }
    static func ease(_ from: Double, _ to: Double, _ time: Double) -> Double {
        let x = min(1, max(0, (time - from) / (to - from)))
        return x * x * x * (x * (x * 6 - 15) + 10)
    }

    /// Where the filmed core is in a window: center and the size of one unit.
    public static func pose(_ time: Double, width: Double, height: Double) -> (x: Double, y: Double, unit: Double) {
        let movie = min(width, height)
        return (width / 2 + value(across, at: time) * movie, height / 2 + (value(down, at: time) - 0.5) * movie, value(dial, at: time) * movie / 1.955)
    }
    /// 0 lies on the movie, 1 is the core's own place in the interface.
    public static func settled(_ time: Double) -> Double { ease(13.4, 15.0, time) }
    /// The other cores fly out of the main one, one after another.
    public static func out(_ index: Int, _ time: Double) -> Double { ease(13.9 + 0.08 * Double(index), 15.4 + 0.08 * Double(index), time) }
}

/// The rings turn exactly as in the movie while it fades, then slow down.
public enum SpaceRings {
    static let inner = [-17.25, -7.5, 2.0, 13.5, 25.0, 41.5, 51.75], middle = [64.5, 38.0, 11.75, -14.75, -40.25, -65.0, -88.5], outer = [-20.75, -10.25, 0.75, 12.5, 24.25, 38.25, 49.5]
    static let last = SpaceIntro.start + 6 * SpaceIntro.step
    public static func angles(movieTime: Double) -> SIMD3<Double> {
        func turn(_ table: [Double], _ offset: Double, _ fast: Double, _ slow: Double) -> Double {
            let after = max(0, movieTime - last), settle = 1.2
            let extra = (fast - slow) * settle * (1 - exp(-after / settle))
            let degrees = SpaceIntro.value(table, at: movieTime) + offset + slow * after + extra
            return degrees.truncatingRemainder(dividingBy: 360) * .pi / 180
        }
        return SIMD3(turn(inner, 1.5, 60, 7), turn(middle, 2, -118, -9), turn(outer, 2, 62, 5))
    }
}

public enum SpaceShader {
    public static let corePoints = 15_000
    public static let ringPoints = 6 * 3 * 170 + 3 * 260 + 240 + 24 * 14
    public static let starPoints = 2_400
    public static let areaPoints = 1_500
    public static let moonPoints = 240

    /// Everything is computed on the graphics chip from the point's number, so there is no particle memory.
    public static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Space {
        float4 clock;    // time, sound level, pixels per point, work
        float4 screen;   // half width, half height, center x, center y (pixels)
        float4 lens;     // unit in pixels, home distance, distance, error
        float4 right;    // xyz, target x
        float4 down;     // xyz, target y
        float4 forward;  // xyz, target z
        float4 rings;    // three angles, brightness
        float4 ball;     // size, offset x, offset y
    };
    struct Dot { float4 position [[position]]; float size [[point_size]]; float4 tint; float soft; float far; };
    static uint hash(uint x) { x ^= x >> 16; x *= 0x7feb352du; x ^= x >> 15; x *= 0x846ca68bu; x ^= x >> 16; return x; }
    static float rnd(uint x) { return float(hash(x) & 0x00ffffffu) / 16777215.0; }

    static Dot place(float3 p, float size, float3 color, float alpha, float soft, constant Space &s) {
        float3 o = p - float3(s.right.w, s.down.w, s.forward.w);
        float depth = dot(o, s.forward.xyz) + s.lens.z;
        Dot d;
        d.soft = soft; d.far = depth;
        if (depth < 0.25 || alpha <= 0.001) { d.position = float4(4.0, 4.0, 0.0, 1.0); d.size = 1.0; d.tint = float4(0.0); return d; }
        float k = s.lens.y / depth;
        float2 px = float2(dot(o, s.right.xyz), dot(o, s.down.xyz)) * k * s.lens.x + s.screen.zw;
        d.position = float4(px.x / s.screen.x - 1.0, 1.0 - px.y / s.screen.y, 0.0, 1.0);
        float wanted = size * k;
        // Points smaller than a pixel get dimmer instead of flickering.
        d.size = clamp(wanted, 1.0, 500.0);
        float fade = min(1.0, wanted) * smoothstep(0.25, 1.0, depth);
        d.tint = float4(color, alpha * fade);
        return d;
    }

    vertex Dot spaceCore(uint id [[vertex_id]], constant Space &s [[buffer(0)]]) {
        float t = s.clock.x, amp = s.clock.y, scale = s.clock.z;
        if (id == 0u) {
            float3 glow = mix(float3(1.0, 0.62, 0.26), float3(1.0, 0.32, 0.16), s.lens.w);
            return place(float3(s.ball.yz, 0.0), s.lens.x * (2.6 + amp * 0.5), glow, 0.30 + 0.20 * amp + 0.06 * s.clock.w, 1.0, s);
        }
        float a = rnd(id * 5u + 1u) * 6.2831853, y = rnd(id * 5u + 2u) * 2.0 - 1.0, q = rnd(id * 5u + 3u), c = rnd(id * 5u + 4u), w = rnd(id * 5u + 5u);
        bool shell = q < 0.72;
        float r = shell ? 0.90 + 0.10 * q / 0.72 : 0.10 + 0.85 * pow((q - 0.72) / 0.28, 1.3);
        float turn = a + t * (shell ? 0.16 : 0.30) + s.clock.w * sin(t * 0.9 + y * 3.0) * 0.10;
        float side = sqrt(max(0.0, 1.0 - y * y));
        float3 n = float3(side * cos(turn), y, side * sin(turn));
        float wave = 0.012 * sin(t * 1.7 + w * 6.28) + amp * (0.10 * sin(t * 8.0 - y * 7.0 + a) + 0.09);
        float front = 0.5 - 0.5 * dot(n, s.forward.xyz);
        float3 color = c < 0.46 ? float3(1.0, 0.60, 0.24) : c < 0.70 ? float3(1.0, 0.88, 0.70) : c < 0.93 ? float3(0.36, 0.62, 1.0) : float3(1.0);
        color = mix(color, float3(1.0, 0.36, 0.18), s.lens.w * 0.75);
        float shine = 0.65 + 0.35 * sin(t * (1.0 + 2.0 * w) + w * 40.0);
        float size = scale * (shell ? 1.7 + 2.6 * w * w : 1.3 + 1.2 * w);
        return place(n * r * (1.0 + wave) * s.ball.x + float3(s.ball.yz, 0.0), size, color, (0.16 + 0.62 * front) * shine * (shell ? 0.85 : 0.75), 0.0, s);
    }

    vertex Dot spaceRing(uint id [[vertex_id]], constant Space &s [[buffer(0)]]) {
        const uint arcs = 6u * 3u * 170u, dots = 3u * 260u, ticks = 240u;
        float scale = s.clock.z, light = s.rings.w;
        float3 orange = mix(float3(1.0, 0.60, 0.24), float3(1.0, 0.32, 0.16), s.lens.w), blue = float3(0.30, 0.58, 1.0);
        float angle, radius, size = 2.1 * scale, alpha = 0.55, soft = 0.0; float3 color = orange;
        if (id < arcs) {
            uint ring = id / (6u * 170u), rest = id % (6u * 170u), arc = rest / 170u, step = rest % 170u;
            float along = float(step) / 169.0, base = ring == 0u ? s.rings.x : ring == 1u ? s.rings.y : s.rings.z;
            float length = ring == 1u ? 0.735 : 0.72;
            angle = base + float(arc) * 1.0471976 + along * length;
            radius = ring == 0u ? 1.415 : ring == 1u ? 1.585 : 1.75;
            color = ring == 1u ? blue : orange;
            alpha = 0.50 * (1.0 - 0.45 * along);
            if (step == 0u) { size = 5.0 * scale; color = float3(1.0, 0.95, 0.88); alpha = 0.95; }
            if (step == 1u) { size = 24.0 * scale; alpha = 0.22; soft = 1.0; }
        } else if (id < arcs + dots) {
            uint rest = id - arcs, ring = rest / 260u;
            angle = float(rest % 260u) / 260.0 * 6.2831853;
            radius = ring == 0u ? 1.44 : ring == 1u ? 1.62 : 1.80;
            size = 1.1 * scale; alpha = 0.20; color = ring == 1u ? blue : orange;
        } else if (id < arcs + dots + ticks) {
            angle = float(id - arcs - dots) / 240.0 * 6.2831853 - s.clock.x * 0.02;
            radius = 1.955; size = 1.7 * scale; alpha = 0.50;
        } else {
            uint rest = id - arcs - dots - ticks;
            angle = float(rest / 14u) / 24.0 * 6.2831853 - s.clock.x * 0.02;
            radius = 1.95 - 0.115 * float(rest % 14u) / 13.0; size = 1.4 * scale; alpha = 0.50;
        }
        // Moving points keep their distance from each other when the camera is near.
        return place(float3(cos(angle), sin(angle), 0.0) * radius, size, color, alpha * light, soft, s);
    }

    vertex Dot spaceStar(uint id [[vertex_id]], constant Space &s [[buffer(0)]]) {
        float a = rnd(id * 3u + 91u) * 6.2831853, y = rnd(id * 3u + 92u) * 2.0 - 1.0, q = rnd(id * 3u + 93u), side = sqrt(max(0.0, 1.0 - y * y));
        float3 p = float3(side * cos(a), y, side * sin(a)) * (9.0 + 22.0 * q);
        float3 color = q < 0.35 ? float3(1.0, 0.74, 0.46) : q < 0.6 ? float3(0.52, 0.70, 1.0) : float3(0.9);
        float shine = 0.6 + 0.4 * sin(s.clock.x * (0.4 + q) + q * 90.0);
        return place(p, s.clock.z * (3.0 + 7.0 * fract(q * 37.0)), color, 0.30 * shine, 0.0, s);
    }

    vertex Dot spaceArea(uint id [[vertex_id]], uint which [[instance_id]], constant Space &s [[buffer(0)]], constant float4 *areas [[buffer(1)]]) {
        // Three rows each: place and arc, color and activity, shape (radius, ball points, ring points, lean).
        float4 area = areas[which * 3u], look = areas[which * 3u + 1u], shape = areas[which * 3u + 2u];
        float t = s.clock.x, scale = s.clock.z;
        float3 color = look.xyz;
        float busy = look.w;
        if (id == 0u) return place(area.xyz, s.lens.x * shape.x * 4.2, color, 0.26 + 0.10 * busy * sin(t * 2.6), 1.0, s);
        uint seed = id * 5u + uint(abs(shape.w) * 1000.0) * 977u + which * 131u;
        float a = rnd(seed) * 6.2831853, y = rnd(seed + 1u) * 2.0 - 1.0, w = rnd(seed + 2u);
        float ball = shape.y, ringed = float(id) - ball;
        float3 p; float size = scale * (1.4 + 1.5 * w * w), alpha = 0.60;
        if (ringed < 0.0) {
            float side = sqrt(max(0.0, 1.0 - y * y)), turn = a + t * (0.25 + 0.9 * busy);
            p = float3(side * cos(turn), y, side * sin(turn)) * shape.x * (0.62 + 0.38 * sqrt(w));
            color = mix(color, float3(1.0), 0.40 * w);
        } else {
            // A closed ring means finished or at rest. While working a part of it travels around.
            float along = ringed / max(1.0, shape.z);
            if (along > 1.0) return place(area.xyz, 0.0, color, 0.0, 0.0, s);
            float turn = along * 6.2831853 - 1.5707963 + t * 1.4 * busy;
            p = float3(cos(turn), sin(turn) * cos(shape.w), sin(turn) * sin(shape.w)) * shape.x * 1.55;
            size = scale * 1.5;
            alpha = along <= area.w ? 0.75 : 0.12;
        }
        return place(area.xyz + p, size, color, alpha, 0.0, s);
    }

    // The same dots inside the traced picture: real light, hidden by what is in front.
    fragment float4 spaceDeep(Dot in [[stage_in]], float2 uv [[point_coord]], constant float4 &gain [[buffer(0)]], texture2d<float> scene [[texture(0)]]) {
        float2 p = uv * 2.0 - 1.0;
        float d = dot(p, p);
        if (d > 1.0 || scene.read(uint2(in.position.xy)).w < in.far - 0.02) discard_fragment();
        float shape = in.soft > 0.5 ? pow(1.0 - d, 3.0) : 1.0 - smoothstep(0.35, 1.0, d);
        return float4(pow(max(in.tint.rgb, float3(0.0)), float3(2.2)) * in.tint.a * shape * gain.x, 0.0);
    }

    fragment float4 spaceLight(Dot in [[stage_in]], float2 uv [[point_coord]]) {
        float2 p = uv * 2.0 - 1.0;
        float d = dot(p, p);
        if (d > 1.0) discard_fragment();
        float shape = in.soft > 0.5 ? pow(1.0 - d, 3.0) : 1.0 - smoothstep(0.35, 1.0, d);
        float a = in.tint.a * shape;
        // Additive light. A little coverage keeps bright parts visible on a light desktop.
        return float4(in.tint.rgb * a, a * 0.55);
    }
    """
}
