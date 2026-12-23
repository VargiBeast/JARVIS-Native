import Foundation

/// The few points of a hand the gestures need, in 0...1 with the origin at the top left, already mirrored.
public struct HandReading: Equatable, Sendable {
    public var thumb: SIMD2<Double>
    public var index: SIMD2<Double>
    public var wrist: SIMD2<Double>
    public var knuckle: SIMD2<Double>
    /// Fingers stretched away from the palm, zero to four.
    public var openFingers: Int
    public init(thumb: SIMD2<Double>, index: SIMD2<Double>, wrist: SIMD2<Double>, knuckle: SIMD2<Double>, openFingers: Int) {
        self.thumb = thumb; self.index = index; self.wrist = wrist; self.knuckle = knuckle; self.openFingers = openFingers
    }
    static func length(_ v: SIMD2<Double>) -> Double { (v.x * v.x + v.y * v.y).squareRoot() }
    /// Gap between thumb and index finger, compared with the size of the hand.
    var gap: Double { Self.length(thumb - index) / max(0.02, Self.length(wrist - knuckle)) }
    var pointer: SIMD2<Double> { (thumb + index) / 2 }
}

public enum HandEvent: Equatable, Sendable {
    case cursor(SIMD2<Double>?)
    /// Pinch and move.
    case drag(SIMD2<Double>)
    /// Two pinching hands moving apart or together.
    case zoom(Double)
    /// A quick pinch, like a click.
    case tap(SIMD2<Double>)
    /// An open hand held still.
    case palm
}

/// Turns camera readings into a small set of safe events. None of them can approve an action.
public struct HandGestures: Sendable {
    private var pinching = false
    private var pinchStarted = 0.0
    private var pinchPlace = SIMD2<Double>.zero
    private var moved = 0.0
    private var last: SIMD2<Double>?
    private var spread: Double?
    private var usedBoth = false
    private var palmSince: Double?
    private var palmPlace = SIMD2<Double>.zero
    private var palmDone = false
    private var missing = 0
    public init() {}

    public mutating func update(_ hands: [HandReading], at now: Double) -> [HandEvent] {
        guard let hand = hands.first else {
            // One dropped frame is not a hand leaving.
            missing += 1
            guard missing == 4 else { return [] }
            self = HandGestures(); missing = 4
            return [.cursor(nil)]
        }
        missing = 0
        if hands.count >= 2, hands[0].gap < 0.45, hands[1].gap < 0.45 {
            let distance = HandReading.length(hands[0].pointer - hands[1].pointer)
            defer { spread = distance }
            usedBoth = true; pinching = true; last = nil; palmSince = nil
            guard let spread, spread > 0.04, distance > 0.04 else { return [.cursor(nil)] }
            return [.cursor(nil), .zoom(min(1.25, max(0.8, distance / spread)))]
        }
        spread = nil
        let raw = hand.pointer
        let point = last.map { $0 + (raw - $0) * 0.5 } ?? raw
        var events: [HandEvent] = [.cursor(point)]
        // Two limits, so a pinch does not flicker on and off.
        let closed = hand.gap < (pinching ? 0.45 : 0.28)
        if closed {
            if !pinching { pinching = true; pinchStarted = now; pinchPlace = point; moved = 0; usedBoth = false }
            else if let last, !usedBoth {
                let step = point - last
                moved += HandReading.length(step)
                if moved > 0.03 { events.append(.drag(step)) }
            }
        } else if pinching {
            pinching = false
            if !usedBoth, moved <= 0.03, now - pinchStarted < 0.6 { events.append(.tap(pinchPlace)) }
            usedBoth = false
        }
        last = point

        if hand.openFingers == 4, !closed, hand.gap > 0.6 {
            if let since = palmSince, HandReading.length(hand.knuckle - palmPlace) < 0.05 {
                if now - since >= 0.8, !palmDone { palmDone = true; events.append(.palm) }
            } else { palmSince = now; palmPlace = hand.knuckle; palmDone = false }
        } else { palmSince = nil; palmDone = false }
        return events
    }
}
