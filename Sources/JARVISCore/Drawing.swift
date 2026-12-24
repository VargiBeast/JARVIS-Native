import Foundation

/// Turns SVG path text into plain points. It understands every path command, absolute and relative.
public enum VectorPath {
    public struct Line: Equatable, Sendable {
        public var points: [SIMD2<Double>]
        public var closed: Bool
        public init(points: [SIMD2<Double>], closed: Bool) { self.points = points; self.closed = closed }
        public var length: Double { zip(points, points.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } }
    }

    private struct Reader {
        let text: [UInt8]
        var at = 0
        init(_ text: String) { self.text = Array(text.utf8) }
        mutating func skip() { while at < text.count, text[at] == 32 || text[at] == 44 || (9...13).contains(text[at]) { at += 1 } }
        /// The next letter, if there is one.
        mutating func command() -> UInt8? {
            skip()
            guard at < text.count, (65...90).contains(text[at]) || (97...122).contains(text[at]) else { return nil }
            at += 1; return text[at - 1]
        }
        mutating func number() -> Double? {
            skip()
            let start = at
            var digits = 0
            if at < text.count, text[at] == 43 || text[at] == 45 { at += 1 }
            while at < text.count, (48...57).contains(text[at]) { at += 1; digits += 1 }
            if at < text.count, text[at] == 46 { at += 1; while at < text.count, (48...57).contains(text[at]) { at += 1; digits += 1 } }
            guard digits > 0 else { at = start; return nil }
            if at < text.count, text[at] == 101 || text[at] == 69 {
                let mark = at
                at += 1
                if at < text.count, text[at] == 43 || text[at] == 45 { at += 1 }
                let first = at
                while at < text.count, (48...57).contains(text[at]) { at += 1 }
                if at == first { at = mark }
            }
            guard let value = Double(String(decoding: text[start..<at], as: UTF8.self)), value.isFinite, abs(value) < 1e5 else { return nil }
            return value
        }
        /// Arc flags may stand together, as in "a5 5 0 0110 10".
        mutating func flag() -> Bool? {
            skip()
            guard at < text.count, text[at] == 48 || text[at] == 49 else { return nil }
            at += 1; return text[at - 1] == 49
        }
        mutating func finished() -> Bool { skip(); return at >= text.count }
    }

    /// Nil when the text is not a path. Curves become short straight pieces.
    public static func lines(_ text: String, pieces: Int = 24) -> [Line]? {
        guard text.utf8.count <= 6000 else { return nil }
        var reader = Reader(text), result: [Line] = [], current: [SIMD2<Double>] = []
        var here = SIMD2<Double>(0, 0), start = here, lastCubic: SIMD2<Double>?, lastQuad: SIMD2<Double>?, total = 0
        func finish(_ closed: Bool) { if current.count > 1 { result.append(.init(points: current, closed: closed)) }; current = [] }
        func line(_ to: SIMD2<Double>) { if current.isEmpty { current = [here] }; current.append(to); here = to }
        while !reader.finished() {
            guard let letter = reader.command() else { return nil }
            let relative = letter >= 97, command = Character(UnicodeScalar(relative ? letter - 32 : letter))
            if total == 0, command != "M" { return nil }
            if command == "Z" {
                if !current.isEmpty { if current.last != start { current.append(start) }; finish(true) }
                here = start; lastCubic = nil; lastQuad = nil; total += 1; continue
            }
            var first = true
            // The same command may be followed by several groups of numbers.
            while true {
                let base = relative ? here : SIMD2<Double>(0, 0)
                let kept = reader.at
                func point() -> SIMD2<Double>? { guard let x = reader.number(), let y = reader.number() else { return nil }; return base + SIMD2(x, y) }
                var cubic: SIMD2<Double>?, quad: SIMD2<Double>?
                switch command {
                case "M":
                    guard let to = point() else { if first { return nil }; reader.at = kept; break }
                    if first { finish(false); here = to; start = to; current = [to] } else { line(to) }
                case "L":
                    guard let to = point() else { if first { return nil }; reader.at = kept; break }
                    line(to)
                case "H":
                    guard let x = reader.number() else { if first { return nil }; reader.at = kept; break }
                    line(SIMD2(base.x + x, here.y))
                case "V":
                    guard let y = reader.number() else { if first { return nil }; reader.at = kept; break }
                    line(SIMD2(here.x, base.y + y))
                case "C", "S":
                    var a = here
                    if command == "C" { guard let given = point() else { if first { return nil }; reader.at = kept; break }; a = given }
                    else if let lastCubic { a = here * 2 - lastCubic }
                    guard let b = point(), let to = point() else { if first || reader.at != kept { return nil }; break }
                    let from = here
                    for i in 1...pieces {
                        let t = Double(i) / Double(pieces), u = 1 - t
                        let wa: Double = 3 * u * u * t, wb: Double = 3 * u * t * t
                        var p: SIMD2<Double> = from * (u * u * u)
                        p += a * wa; p += b * wb; p += to * (t * t * t)
                        line(p)
                    }
                    cubic = b
                case "Q", "T":
                    var a = here
                    if command == "Q" { guard let given = point() else { if first { return nil }; reader.at = kept; break }; a = given }
                    else if let lastQuad { a = here * 2 - lastQuad }
                    guard let to = point() else { if first || reader.at != kept { return nil }; break }
                    let from = here
                    for i in 1...pieces {
                        let t = Double(i) / Double(pieces), u = 1 - t
                        var p: SIMD2<Double> = from * (u * u)
                        p += a * (2 * u * t); p += to * (t * t)
                        line(p)
                    }
                    quad = a
                case "A":
                    guard let rx = reader.number() else { if first { return nil }; reader.at = kept; break }
                    guard let ry = reader.number(), let turn = reader.number(), let large = reader.flag(), let sweep = reader.flag(), let to = point() else { return nil }
                    arc(from: here, to: to, rx: abs(rx), ry: abs(ry), turn: turn * .pi / 180, large: large, sweep: sweep, pieces: pieces).forEach(line)
                default: return nil
                }
                if reader.at == kept { break }
                lastCubic = cubic; lastQuad = quad
                first = false; total += 1
                if total > 600 { return nil }
            }
        }
        finish(false)
        return result.isEmpty ? nil : result
    }

    /// From the SVG standard: the two end points and the radii decide where the middle is.
    private static func arc(from: SIMD2<Double>, to: SIMD2<Double>, rx: Double, ry: Double, turn: Double, large: Bool, sweep: Bool, pieces: Int) -> [SIMD2<Double>] {
        guard rx > 0.01, ry > 0.01, from != to else { return [to] }
        let c = cos(turn), s = sin(turn), half = (from - to) / 2
        let p = SIMD2(c * half.x + s * half.y, c * half.y - s * half.x)
        let fit = (p.x * p.x) / (rx * rx) + (p.y * p.y) / (ry * ry), grow = fit > 1 ? fit.squareRoot() : 1
        let a = rx * grow, b = ry * grow
        let under = a * a * p.y * p.y + b * b * p.x * p.x
        let share = max(0, (a * a * b * b - under) / under).squareRoot() * (large == sweep ? -1 : 1)
        let m = SIMD2(share * a * p.y / b, -share * b * p.x / a), middle = (from + to) / 2
        let center = SIMD2(c * m.x - s * m.y + middle.x, s * m.x + c * m.y + middle.y)
        let begin = atan2((p.y - m.y) / b, (p.x - m.x) / a)
        var sweepAngle = atan2((-p.y - m.y) / b, (-p.x - m.x) / a) - begin
        if sweep && sweepAngle < 0 { sweepAngle += 2 * .pi }
        if !sweep && sweepAngle > 0 { sweepAngle -= 2 * .pi }
        let count = max(4, Int((abs(sweepAngle) / (2 * .pi) * Double(pieces) * 2).rounded()))
        return (1...count).map { i in
            if i == count { return to }
            let angle = begin + sweepAngle * Double(i) / Double(count), x = a * cos(angle), y = b * sin(angle)
            return SIMD2(c * x - s * y + center.x, s * x + c * y + center.y)
        }
    }
}

/// A picture as JARVIS plans it: named parts from back to front on a 600 by 600 canvas.
public struct Picture: Codable, Equatable, Sendable {
    public struct Shape: Codable, Equatable, Sendable {
        public var part: String
        public var d: String
        public var fill: String
        /// A second color makes the fill change from top to bottom.
        public var fill2: String?
        public var stroke: String
        public var width: Double
        public var opacity: Double
        public init(part: String, d: String, fill: String = "none", fill2: String? = nil, stroke: String = "none", width: Double = 0, opacity: Double = 1) {
            self.part = part; self.d = d; self.fill = fill; self.fill2 = fill2; self.stroke = stroke; self.width = width; self.opacity = opacity
        }
    }
    public static let side = 600.0
    public var background: String
    public var shapes: [Shape]
    public init(background: String = "#ffffff", shapes: [Shape]) { self.background = background; self.shapes = shapes }

    private static let names = ["black": "#000000", "white": "#ffffff", "red": "#e03131", "blue": "#1971c2", "green": "#2f9e44", "yellow": "#ffd43b", "orange": "#f76707", "purple": "#7048e8", "pink": "#f783ac", "brown": "#8b5a2b", "gray": "#868e96", "grey": "#868e96"]
    static func color(_ raw: Any?) -> String? {
        guard let text = (raw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return nil }
        if ["none", "transparent", ""].contains(text) { return "none" }
        if let name = names[text] { return name }
        let digits = text.hasPrefix("#") ? String(text.dropFirst()) : text
        guard digits.allSatisfy(\.isHexDigit) else { return nil }
        if digits.count == 3 { return "#" + digits.map { "\($0)\($0)" }.joined() }
        return digits.count == 6 ? "#" + digits : digits.count == 8 ? "#" + digits.prefix(6) : nil
    }

    /// Reads what the model sent. A broken shape is left out instead of ruining the picture.
    public static func decode(_ raw: String) -> Picture? {
        guard let open = raw.firstIndex(where: { $0 == "{" || $0 == "[" }), let close = raw.lastIndex(where: { $0 == "}" || $0 == "]" }), open < close,
              let json = try? JSONSerialization.jsonObject(with: Data(raw[open...close].utf8)) else { return nil }
        let object = json as? [String: Any]
        guard let items = (object?["shapes"] ?? object?["paths"] ?? json) as? [[String: Any]] else { return nil }
        let shapes = items.prefix(160).compactMap { item -> Shape? in
            guard let d = item["d"] as? String, d.count <= 6000, VectorPath.lines(d) != nil else { return nil }
            func number(_ key: String) -> Double? { (item[key] as? NSNumber)?.doubleValue ?? (item[key] as? String).flatMap(Double.init) }
            var shape = Shape(part: String(((item["part"] as? String) ?? "").prefix(60)), d: d, fill: color(item["fill"]) ?? "none", stroke: color(item["stroke"]) ?? "none")
            if let second = color(item["fill2"]), second != "none", shape.fill != "none", second != shape.fill { shape.fill2 = second }
            shape.width = min(60, max(0, number("width") ?? (shape.stroke == "none" ? 0 : 2)))
            shape.opacity = min(1, max(0.05, number("opacity") ?? 1))
            if shape.fill == "none" && (shape.stroke == "none" || shape.width == 0) { return nil }
            return shape
        }
        guard !shapes.isEmpty else { return nil }
        return Picture(background: { let found = color(object?["background"]) ?? "none"; return found == "none" ? "#ffffff" : found }(), shapes: shapes)
    }

    public var json: String { (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "{}" }

    // MARK: Checks in code

    /// The everyday name of a color.
    static func family(_ hex: String) -> String? {
        guard hex.count == 7, let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        let r = Double(value >> 16 & 255) / 255, g = Double(value >> 8 & 255) / 255, b = Double(value & 255) / 255
        let high = max(r, g, b), low = min(r, g, b), spread = high - low, light = (high + low) / 2
        if high < 0.18 { return "black" }
        if spread < 0.10 { return light > 0.88 ? "white" : light < 0.22 ? "black" : "gray" }
        var hue = high == r ? (g - b) / spread : high == g ? 2 + (b - r) / spread : 4 + (r - g) / spread
        hue *= 60; if hue < 0 { hue += 360 }
        if (12..<50).contains(hue) && high < 0.70 { return "brown" }
        switch hue {
        case ..<14: return light > 0.72 ? "pink" : "red"
        case ..<42: return "orange"
        case ..<70: return "yellow"
        case ..<170: return "green"
        case ..<255: return "blue"
        case ..<295: return "purple"
        case ..<345: return light > 0.55 || hue > 310 ? "pink" : "purple"
        default: return light > 0.72 ? "pink" : "red"
        }
    }

    /// Faults anyone can measure, so the model is told about them exactly.
    public func problems(colors: [String] = [], simple: Bool = false, lineArt: Bool = false) -> [String] {
        var found: [String] = []
        if shapes.count < (simple || lineArt ? 5 : 12) { found.append("It has only \(shapes.count) shapes, so it looks empty. Add the parts that make the subject recognizable, plus light and shadow.") }
        let points = shapes.flatMap { VectorPath.lines($0.d, pieces: 8) ?? [] }.flatMap(\.points)
        if !points.isEmpty {
            let outside = points.filter { $0.x < -20 || $0.y < -20 || $0.x > Self.side + 20 || $0.y > Self.side + 20 }.count
            if Double(outside) / Double(points.count) > 0.30 { found.append("Much of it lies outside the 0 to 600 canvas. Move and scale it so everything shows.") }
            let across: [Double] = points.map { min(Self.side, max(0, $0.x)) }, down: [Double] = points.map { min(Self.side, max(0, $0.y)) }
            let width: Double = (across.max() ?? 0) - (across.min() ?? 0), height: Double = (down.max() ?? 0) - (down.min() ?? 0)
            if max(width, height) < 320 { found.append("It fills only \(Int(width)) by \(Int(height)) of the canvas. Make the subject large, about 450 across.") }
        }
        if !lineArt {
            let fills = shapes.filter { $0.fill != "none" }.map(\.fill)
            if fills.count < 3 { found.append("It is almost only lines. Give the parts filled colors.") }
            else if !simple && Set(fills + shapes.compactMap(\.fill2)).count < 4 { found.append("It uses too few colors. Add lighter and darker shades for form.") }
            let families = Set((fills + shapes.compactMap(\.fill2) + shapes.map(\.stroke)).compactMap { Self.family($0) })
            let lacking = colors.filter { !families.contains($0) }
            if !lacking.isEmpty { found.append("The user asked for \(lacking.joined(separator: " and ")), and it is not there.") }
        }
        return found
    }

    // MARK: Showing it

    /// A page that draws the picture stroke by stroke. Only checked numbers and colors go into it.
    public var page: String {
        var definitions = "", body = ""
        for (index, shape) in shapes.enumerated() {
            guard let lines = VectorPath.lines(shape.d) else { continue }
            // Written again from the points that were read, so no text from the model reaches the page.
            let d = lines.map { line in
                line.points.enumerated().map { ($0.offset == 0 ? "M" : "L") + String(format: "%.1f %.1f", $0.element.x, $0.element.y) }.joined() + (line.closed ? "Z" : "")
            }.joined()
            var fill = Self.color(shape.fill) ?? "none"
            if let second = shape.fill2.flatMap({ Self.color($0) }), second != "none", fill != "none" {
                definitions += "<linearGradient id=\"g\(index)\" x1=\"0\" y1=\"0\" x2=\"0\" y2=\"1\"><stop offset=\"0\" stop-color=\"\(fill)\"/><stop offset=\"1\" stop-color=\"\(second)\"/></linearGradient>"
                fill = "url(#g\(index))"
            }
            let stroke = Self.color(shape.stroke) ?? "none", delay = String(format: "%.2f", Double(index) * min(0.09, 5 / Double(max(1, shapes.count))))
            body += "<path pathLength=\"1\" d=\"\(d)\" fill=\"\(fill)\" stroke=\"\(stroke)\" stroke-width=\"\(String(format: "%.1f", shape.width))\" style=\"--o:\(String(format: "%.2f", shape.opacity));animation-delay:\(delay)s\"/>"
        }
        return """
        <!doctype html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'"><title>JARVIS drawing</title>
        <style>body{margin:0;background:#0c0f16;display:grid;place-items:center;min-height:100vh}svg{width:min(92vw,92vh);background:\(Self.color(background) ?? "#ffffff");border-radius:20px;box-shadow:0 20px 90px #000a}path{stroke-linecap:round;stroke-linejoin:round;stroke-dasharray:1;stroke-dashoffset:1;fill-opacity:0;opacity:var(--o);animation:draw .9s ease-out forwards}@keyframes draw{60%{fill-opacity:0}to{stroke-dashoffset:0;fill-opacity:1}}@media(prefers-reduced-motion:reduce){path{animation-duration:.01s;animation-delay:0s!important}}</style></head>
        <body><svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 600 600"><defs>\(definitions)</defs>\(body)</svg></body></html>
        """
    }

    /// Lines for a mouse, longest work first within a limit, so drawing on a website ends in reasonable time.
    public func mouseLines(limit: Int = 90) -> [VectorPath.Line] {
        var all = shapes.flatMap { VectorPath.lines($0.d, pieces: 14) ?? [] }
            .map { line in VectorPath.Line(points: line.points.map { SIMD2(min(Self.side, max(0, $0.x)), min(Self.side, max(0, $0.y))) }, closed: line.closed) }
            .filter { $0.length >= 6 }
        if all.count > limit { let least = all.map(\.length).sorted(by: >)[limit - 1]; all = Array(all.filter { $0.length >= least }.prefix(limit)) }
        return all
    }
}

/// Another framework has a Picture as well.
public typealias DrawnPicture = Picture

public enum DrawingPrompt {
    public static let schema = #"{"type":"object","properties":{"background":{"type":"string","description":"six-digit hex color"},"shapes":{"type":"array","items":{"type":"object","properties":{"part":{"type":"string","description":"what this shape is, for example left ear"},"d":{"type":"string","description":"SVG path"},"fill":{"type":"string"},"fill2":{"type":"string","description":"second color, bottom of the shape"},"stroke":{"type":"string"},"width":{"type":"number"},"opacity":{"type":"number"}},"required":["part","d","fill","stroke","width"]}}},"required":["background","shapes"]}"#
    public static let reviewSchema = #"{"type":"object","properties":{"seen":{"type":"string","description":"what the picture shows, as someone who does not know the request"},"matches":{"type":"boolean"},"fixes":{"type":"string","description":"the most important changes, with coordinates"}},"required":["seen","matches","fixes"]}"#

    public static let rules = """
    You are an illustrator who draws with vector shapes on a canvas that is 600 wide and 600 high. x grows to the right, y grows DOWN, and 300 300 is the middle.
    Return JSON with background and shapes. Shapes are painted in order, so the ones farthest back come first.
    First decide the pose, the proportions and where each part goes. Parts must touch or overlap where they belong together. Keep the subject large, inside 40 to 560.
    Use C and Q curves for anything living or soft, and closed shapes ending in Z for filled parts. Straight lines only for things that are straight.
    Use 25 to 70 shapes: surroundings, a soft shadow on the ground, the large forms, then the parts that make the subject recognizable, then darker shapes for shadow, lighter shapes for light, and small details last. Use fill2 to shade large forms.
    Eyes get a highlight. Outlines are a darker shade of the fill, not black, and 2 to 5 wide.
    Colors are six-digit hex, or none. Use only path geometry, no text.
    """
    public static let lineRules = """
    You plan a line drawing that a mouse will draw on a canvas 600 wide and 600 high. x grows to the right, y grows DOWN, and 300 300 is the middle.
    Return JSON with background and shapes. Every shape is one pen line: fill none, stroke #1e1e1e, width 3.
    Use 12 to 45 long flowing lines with C and Q curves. Leave out any line that would be hidden behind something. Start with the outline of the subject, then the parts that make it recognizable, then details. Keep the subject large, inside 40 to 560.
    """

    public static func ask(subject: String, details: String, colors: [String], style: String?) -> String {
        var text = "DRAW: \(subject.prefix(400))"
        if !details.isEmpty { text += "\nDETAILS: \(details.prefix(600))" }
        if !colors.isEmpty { text += "\nCOLORS THE USER NAMED: " + colors.joined(separator: ", ") }
        if let style { text += "\nSTYLE: " + style }
        return text + "\nDraw exactly this subject, not something similar."
    }
    public static func change(_ picture: Picture, wish: String) -> String {
        "THE PICTURE NOW:\n\(picture.json.prefix(30_000))\nCHANGE: \(wish.prefix(600))\nReturn the whole picture with the change. Keep everything else as it is."
    }
    public static func fix(_ picture: Picture, faults: [String]) -> String {
        "THE PICTURE NOW:\n\(picture.json.prefix(30_000))\nWHAT IS WRONG WITH IT:\n" + faults.map { "- " + $0.prefix(700) }.joined(separator: "\n") + "\nReturn a better, complete picture. Redraw parts that are badly shaped instead of moving them a little."
    }
    public static func review(subject: String) -> String {
        "Look at the picture as a strict art teacher. Say what it shows to someone who does not know the request. The request was: \(subject.prefix(400)). matches is true only if a stranger would recognize that at once, all its main parts are there and in the right place, and nothing floats or is cut off. In fixes, name the most important changes and where they are on the 600 by 600 canvas."
    }
    public static func verdict(_ raw: String) -> (seen: String, matches: Bool, fixes: String)? {
        guard let open = raw.firstIndex(of: "{"), let close = raw.lastIndex(of: "}"), open < close,
              let object = try? JSONSerialization.jsonObject(with: Data(raw[open...close].utf8)) as? [String: Any], let matches = object["matches"] as? Bool else { return nil }
        return ((object["seen"] as? String) ?? "", matches, (object["fixes"] as? String) ?? "")
    }
}
