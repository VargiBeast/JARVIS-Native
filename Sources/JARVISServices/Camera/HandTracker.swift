import Foundation
import JARVISCore
import Vision

/// Finds hands in camera frames on this Mac. Frames are read once and thrown away.
@MainActor
public final class HandTracker {
    private let camera: any CameraSource
    private var task: Task<Void, Never>?
    public init(camera: any CameraSource = MacCamera()) { self.camera = camera }

    public func start(_ onHands: @escaping @MainActor ([HandReading]) -> Void, stopped: @escaping @MainActor (String) -> Void) {
        guard task == nil else { return }
        task = Task { [camera] in
            do {
                guard let device = await camera.devices().first else { throw CameraFailure("No camera found.") }
                let detector = HandDetector()
                for try await frame in try await camera.preview(device: device.id) {
                    let hands = await detector.read(frame)
                    guard !Task.isCancelled else { return }
                    onHands(hands)
                }
                throw CameraFailure("The camera stopped.")
            } catch {
                guard !Task.isCancelled else { return }
                camera.stop()
                stopped(error.localizedDescription)
            }
        }
    }
    public func stop() {
        guard let task else { return }
        task.cancel(); self.task = nil
        camera.stop()
    }
}

private actor HandDetector {
    func read(_ frame: Data) -> [HandReading] {
        let request = VNDetectHumanHandPoseRequest()
        request.maximumHandCount = 2
        guard (try? VNImageRequestHandler(data: frame, options: [:]).perform([request])) != nil else { return [] }
        let hands: [HandReading] = (request.results ?? []).compactMap { Self.reading($0) }
        return hands.sorted { left, right in left.wrist.x < right.wrist.x }
    }

    private static func reading(_ hand: VNHumanHandPoseObservation) -> HandReading? {
        guard let points = try? hand.recognizedPoints(.all) else { return nil }
        // Mirrored, so moving right on camera means right on screen.
        func place(_ name: VNHumanHandPoseObservation.JointName) -> SIMD2<Double>? {
            guard let point = points[name], point.confidence > 0.35 else { return nil }
            return SIMD2(1 - Double(point.location.x), 1 - Double(point.location.y))
        }
        guard let thumb = place(.thumbTip), let index = place(.indexTip), let wrist = place(.wrist), let knuckle = place(.middleMCP) else { return nil }
        func length(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double {
            let d = a - b
            return (d.x * d.x + d.y * d.y).squareRoot()
        }
        let fingers: [(VNHumanHandPoseObservation.JointName, VNHumanHandPoseObservation.JointName)] =
            [(.indexTip, .indexPIP), (.middleTip, .middlePIP), (.ringTip, .ringPIP), (.littleTip, .littlePIP)]
        var open = 0
        for (tip, middle) in fingers {
            if let tip = place(tip), let middle = place(middle), length(tip, wrist) > length(middle, wrist) * 1.15 { open += 1 }
        }
        return HandReading(thumb: thumb, index: index, wrist: wrist, knuckle: knuckle, openFingers: open)
    }
}
