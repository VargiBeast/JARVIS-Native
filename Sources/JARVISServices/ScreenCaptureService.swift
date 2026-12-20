import Foundation
import JARVISCore
#if canImport(ScreenCaptureKit)
import ScreenCaptureKit
import CoreMedia
import CoreImage
#endif

/// Abstraction over screen capture so tests can inject a mock without ScreenCaptureKit.
public protocol ScreenCapturing: Sendable {
    func requestPermission() async -> Bool
    func listTargets() async throws -> [LiveViewTarget]
    func captureFrame(target: LiveViewTarget) async throws -> (Data, Int, Int, String)
}

public enum ScreenCaptureError: LocalizedError, Sendable, Equatable {
    case permissionDenied
    case unavailable
    case targetMissing
    case captureFailed(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .permissionDenied: "Screen Recording permission was denied."
        case .unavailable: "Screen capture is unavailable on this platform."
        case .targetMissing: "The selected capture target is no longer available."
        case .captureFailed(let detail): "Screen capture failed: \(detail)"
        case .cancelled: "Screen capture cancelled."
        }
    }
}

#if canImport(ScreenCaptureKit)
@available(macOS 14.0, *)
public struct ScreenCaptureKitService: ScreenCapturing {
    public init() {}

    public func requestPermission() async -> Bool {
        do {
            _ = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            return true
        } catch {
            return false
        }
    }

    public func listTargets() async throws -> [LiveViewTarget] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        var targets: [LiveViewTarget] = []
        for display in content.displays {
            targets.append(LiveViewTarget(
                kind: .display,
                displayName: "Display \(display.displayID)"
            ))
        }
        for window in content.windows.prefix(40) {
            let title = window.title?.isEmpty == false ? window.title! : "Window"
            let app = window.owningApplication?.applicationName
            targets.append(LiveViewTarget(
                kind: .applicationWindow,
                displayName: title,
                applicationName: app
            ))
        }
        return targets
    }

    public func captureFrame(target: LiveViewTarget) async throws -> (Data, Int, Int, String) {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let filter: SCContentFilter
        switch target.kind {
        case .display:
            guard let display = content.displays.first else { throw ScreenCaptureError.targetMissing }
            filter = SCContentFilter(display: display, excludingWindows: [])
        case .applicationWindow:
            guard let window = content.windows.first(where: { ($0.title ?? "") == target.displayName })
                    ?? content.windows.first else {
                throw ScreenCaptureError.targetMissing
            }
            filter = SCContentFilter(desktopIndependentWindow: window)
        }

        if #available(macOS 14.0, *) {
            let config = SCStreamConfiguration()
            config.width = 1280
            config.height = 720
            config.showsCursor = false
            config.pixelFormat = kCVPixelFormatType_32BGRA
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            guard let data = image.pngDataFallback() else {
                throw ScreenCaptureError.captureFailed("Unable to encode frame.")
            }
            let hash = stableHash(data)
            return (data, image.width, image.height, hash)
        } else {
            throw ScreenCaptureError.unavailable
        }
    }

    private func stableHash(_ data: Data) -> String {
        var hash: UInt64 = 1469598103934665603
        for byte in data {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(hash, radix: 16)
    }
}

#if canImport(AppKit)
import AppKit
private extension CGImage {
    func pngDataFallback() -> Data? {
        let rep = NSBitmapImageRep(cgImage: self)
        return rep.representation(using: .png, properties: [:])
    }
}
#else
private extension CGImage {
    func pngDataFallback() -> Data? { nil }
}
#endif
#endif

/// Deterministic mock capturer for tests and non-macOS toolchains.
public final class MockScreenCaptureService: ScreenCapturing, @unchecked Sendable {
    public var permissionGranted: Bool
    public var targets: [LiveViewTarget]
    public var frames: [(Data, Int, Int, String)]
    private var index: Int = 0
    private let lock = NSLock()

    public init(
        permissionGranted: Bool = true,
        targets: [LiveViewTarget] = [LiveViewTarget(kind: .display, displayName: "Display 1")],
        frames: [(Data, Int, Int, String)] = [(Data([1, 2, 3]), 100, 100, "abc")]
    ) {
        self.permissionGranted = permissionGranted
        self.targets = targets
        self.frames = frames
    }

    public func requestPermission() async -> Bool { permissionGranted }

    public func listTargets() async throws -> [LiveViewTarget] {
        guard permissionGranted else { throw ScreenCaptureError.permissionDenied }
        return targets
    }

    public func captureFrame(target: LiveViewTarget) async throws -> (Data, Int, Int, String) {
        guard permissionGranted else { throw ScreenCaptureError.permissionDenied }
        guard !frames.isEmpty else { throw ScreenCaptureError.captureFailed("No frames") }
        lock.lock()
        let frame = frames[index % frames.count]
        index += 1
        lock.unlock()
        return frame
    }
}
