import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import JARVISCore

/// Paints a planned picture, so JARVIS can look at its own work and show it without a browser.
public enum PictureRenderer {
    public static func png(_ picture: Picture, side: Int = 1000) -> Data? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        func color(_ hex: String) -> CGColor? {
            guard hex.count == 7, let value = UInt32(hex.dropFirst(), radix: 16) else { return nil }
            return CGColor(colorSpace: space, components: [CGFloat(value >> 16 & 255) / 255, CGFloat(value >> 8 & 255) / 255, CGFloat(value & 255) / 255, 1])
        }
        context.setFillColor(color(picture.background) ?? CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        // The plan has its corner at the top left.
        let scale = CGFloat(side) / CGFloat(Picture.side)
        context.translateBy(x: 0, y: CGFloat(side)); context.scaleBy(x: scale, y: -scale)
        context.setLineCap(.round); context.setLineJoin(.round)
        for shape in picture.shapes {
            guard let lines = VectorPath.lines(shape.d, pieces: 32) else { continue }
            let path = CGMutablePath()
            for line in lines {
                path.addLines(between: line.points.map { CGPoint(x: $0.x, y: $0.y) })
                if line.closed { path.closeSubpath() }
            }
            context.saveGState()
            context.setAlpha(CGFloat(shape.opacity))
            if let fill = color(shape.fill) {
                context.addPath(path)
                if let second = shape.fill2.flatMap({ color($0) }), let gradient = CGGradient(colorsSpace: space, colors: [fill, second] as CFArray, locations: [0, 1]) {
                    let box = path.boundingBoxOfPath
                    context.saveGState(); context.clip()
                    context.drawLinearGradient(gradient, start: CGPoint(x: box.midX, y: box.minY), end: CGPoint(x: box.midX, y: box.maxY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    context.restoreGState()
                } else { context.setFillColor(fill); context.fillPath() }
            }
            if shape.width > 0, let stroke = color(shape.stroke) {
                context.addPath(path); context.setStrokeColor(stroke); context.setLineWidth(CGFloat(shape.width)); context.strokePath()
            }
            context.restoreGState()
        }
        guard let image = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, nil)
        return CGImageDestinationFinalize(target) ? data as Data : nil
    }
}

/// Draws the way a person does: plan, draw, step back, look, fix.
@MainActor
public struct DrawingArtist {
    public struct Order: Sendable {
        public var subject: String
        public var details = ""
        public var colors: [String] = []
        public var style: String?
        /// Pen lines for a mouse instead of a filled picture.
        public var lineArt = false
        /// The last picture and what should be different.
        public var previous: Picture?
        public var wish = ""
        public init(subject: String) { self.subject = subject }
    }
    public struct Result: Sendable {
        public var picture: Picture
        public var png: Data
        /// True only when the model looked at the finished picture and recognized the subject.
        public var confirmed: Bool
        public var looked: Bool
        public var seen: String
    }
    public struct Problem: LocalizedError { public let errorDescription: String? }

    /// Rules, message, shape of the answer, picture to look at, effort. Gives back the model's text.
    public typealias Ask = @MainActor (_ system: String, _ text: String, _ schema: String, _ image: Data?, _ effort: ModelEffort) async throws -> String
    let ask: Ask
    let canLook: Bool
    var rounds = 3
    var patience: Duration = .seconds(75)
    public init(canLook: Bool, ask: @escaping Ask) { self.canLook = canLook; self.ask = ask }

    public func draw(_ order: Order, progress: @MainActor (String) -> Void) async throws -> Result {
        let clock = ContinuousClock(), began = clock.now
        let system = order.lineArt ? DrawingPrompt.lineRules : DrawingPrompt.rules
        let simple = ["simple", "minimal", "enkel"].contains(order.style ?? "") || order.colors.contains("black") && order.colors.contains("white") && order.colors.count == 2
        let task = DrawingPrompt.ask(subject: order.subject, details: order.details, colors: order.colors, style: order.style)
        var text = order.previous.map { task + "\n" + DrawingPrompt.change($0, wish: order.wish) } ?? task
        var best: Result?, bestScore = -1
        for round in 1...rounds {
            progress(round == 1 ? "Planning the picture" : "Improving it, version \(round)")
            let raw: String
            do { raw = try await ask(system, text, DrawingPrompt.schema, best?.png, .medium) }
            catch { if Task.isCancelled || best == nil { throw error }; break }
            try Task.checkCancellation()
            guard let picture = Picture.decode(raw), let png = PictureRenderer.png(picture) else {
                text = task + "\nThe last answer held no usable shapes. Return JSON with background and shapes, each with part, d, fill, stroke and width."
                continue
            }
            var faults = picture.problems(colors: order.colors, simple: simple, lineArt: order.lineArt)
            var result = Result(picture: picture, png: png, confirmed: false, looked: false, seen: "")
            let left = clock.now - began < patience
            // Looking costs time, so faults that code can measure are fixed first.
            if canLook, faults.isEmpty || round == rounds || !left {
                progress("Looking at the result")
                let wanted = order.previous == nil ? order.subject : order.subject + ", with this change: " + order.wish
                if let answer = try? await ask("You judge drawings honestly and briefly.", DrawingPrompt.review(subject: wanted), DrawingPrompt.reviewSchema, png, .low), let verdict = DrawingPrompt.verdict(answer) {
                    result.looked = true; result.confirmed = verdict.matches && faults.isEmpty; result.seen = String(verdict.seen.prefix(300))
                    if !verdict.matches { faults.append("Someone who looked at it saw: \(verdict.seen). \(verdict.fixes)") }
                }
                try Task.checkCancellation()
            }
            let score = (result.confirmed ? 1000 : 0) + (result.looked && faults.isEmpty ? 100 : 0) + max(0, 50 - faults.count * 10) + min(20, picture.shapes.count / 2)
            if score >= bestScore { best = result; bestScore = score }
            // Good, or as good as this model gets in the time a person wants to wait.
            if faults.isEmpty || !left { break }
            text = task + "\n" + DrawingPrompt.fix(picture, faults: faults)
        }
        guard let best else { throw Problem(errorDescription: "The model gave me no shapes I could draw. Try again, or pick a stronger model in Settings → Mind.") }
        return best
    }
}
