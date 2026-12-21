@preconcurrency import AVFoundation
import CoreImage
import Foundation

public struct CameraDevice: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
}

public struct CameraFailure: LocalizedError, Sendable {
    let message: String
    init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public protocol CameraSource: Sendable {
    func devices() async -> [CameraDevice]
    @MainActor func preview(device: String) async throws -> AsyncThrowingStream<Data, Error>
    func stop()
}

/// All session state and delegate work is confined to one serial queue.
/// The stream holds at most one pending preview. No movie or file output.
public final class MacCamera: NSObject, CameraSource, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "jarvis.camera", qos: .userInitiated)
    private let context = CIContext()
    private var session: AVCaptureSession?
    private var output: AVCaptureVideoDataOutput?
    private var sink: AsyncThrowingStream<Data, Error>.Continuation?
    private var deadline: DispatchWorkItem?
    private var last = -Double.infinity

    public override init() { super.init() }

    private func discover() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInWideAngleCamera, .external],
                                         mediaType: .video, position: .unspecified).devices
    }

    public func devices() async -> [CameraDevice] {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: self.discover().map {
                    CameraDevice(id: $0.uniqueID, name: $0.localizedName)
                })
            }
        }
    }

    static func authorize(_ status: AVAuthorizationStatus, request: @Sendable () async -> Bool) async throws {
        if status == .authorized { return }
        if status == .notDetermined, await request() { return }
        throw CameraFailure("Camera unavailable. Check System Settings → Privacy & Security → Camera.")
    }

    @MainActor public func preview(device: String) async throws -> AsyncThrowingStream<Data, Error> {
        guard Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") != nil else {
            throw CameraFailure("Launch the packaged JARVIS.app to enable camera permissions.")
        }
        try Task.checkCancellation()
        try await Self.authorize(AVCaptureDevice.authorizationStatus(for: .video)) {
            await AVCaptureDevice.requestAccess(for: .video)
        }
        try Task.checkCancellation()
        let pair = AsyncThrowingStream<Data, Error>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let (stream, continuation) = pair
        queue.async {
            self.finish()
            self.sink = continuation
            do {
                guard let camera = self.discover().first(where: { $0.uniqueID == device }) else {
                    throw CameraFailure("Camera disconnected. Refresh devices and try again.")
                }
                let input = try AVCaptureDeviceInput(device: camera)
                let session = AVCaptureSession()
                let output = AVCaptureVideoDataOutput()
                output.alwaysDiscardsLateVideoFrames = true
                output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                guard session.canAddInput(input) else { throw CameraFailure("Camera input unavailable.") }
                session.addInput(input)
                if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
                guard session.canAddOutput(output) else { throw CameraFailure("Unsupported camera format.") }
                session.addOutput(output)
                self.session = session
                self.output = output
                output.setSampleBufferDelegate(self, queue: self.queue)
                self.last = -.infinity
                session.startRunning()
                guard session.isRunning else { throw CameraFailure("Camera failed to start. Check other apps.") }
                self.watchForStall()
            } catch { self.finish(error) }
        }
        return stream
    }

    private func watchForStall() {
        deadline?.cancel()
        let timer = DispatchWorkItem { [weak self] in
            self?.finish(CameraFailure("Camera stopped delivering frames. Check the connection and restart."))
        }
        deadline = timer
        queue.asyncAfter(deadline: .now() + 5, execute: timer)
    }

    public func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                              from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard output === self.output, now - last >= 0.05 else { return }
        last = now
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let data = context.jpegRepresentation(of: CIImage(cvPixelBuffer: buffer),
                    colorSpace: CGColorSpaceCreateDeviceRGB()) else {
            finish(CameraFailure("Could not convert camera frame."))
            return
        }
        sink?.yield(data)
        watchForStall()
    }

    public func stop() { queue.async { self.finish() } }

    private func finish(_ error: Error? = nil) {
        deadline?.cancel()
        deadline = nil
        output?.setSampleBufferDelegate(nil, queue: nil)
        session?.stopRunning()
        session = nil
        output = nil
        sink?.finish(throwing: error)
        sink = nil
    }
}
