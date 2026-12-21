import Foundation
import JARVISCore
#if canImport(ScreenCaptureKit)
import ScreenCaptureKit
import CoreMedia
import CoreImage
#endif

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
        for window in content.windows.prefix(48) {
            let title = (window.title?.isEmpty == false) ? window.title! : "Window"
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
        let width: Int
        let height: Int

        if target.kind == .display {
            guard let display = content.displays.first else {
                throw ScreenCaptureError.targetMissing
            }
            filter = SCContentFilter(display: display, excludingWindows: [])
            width = min(display.width, 1280)
            height = min(display.height, 720)
        } else {
            let match = content.windows.first { window in
                let title = window.title ?? ""
                let app = window.owningApplication?.applicationName ?? ""
                if !target.displayName.isEmpty && title == target.displayName { return true }
                if let appName = target.applicationName, !appName.isEmpty, app == appName { return true }
                return false
            }
            if let window = match {
                filter = SCContentFilter(desktopIndependentWindow: window)
                width = min(Int(window.frame.width), 1280)
                height = min(Int(window.frame.height), 720)
            } else {
                guard let display = content.displays.first else {
                    throw ScreenCaptureError.targetMissing
                }
                filter = SCContentFilter(display: display, excludingWindows: [])
                width = min(display.width, 1280)
                height = min(display.height, 720)
            }
        }

        let config = SCStreamConfiguration()
        config.width = max(width, 320)
        config.height = max(height, 200)
        config.showsCursor = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.scalesToFit = true

        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard let data = image.pngDataFallback() else {
            throw ScreenCaptureError.captureFailed("Unable to encode frame.")
        }
        return (data, image.width, image.height, stableHash(data))
    }

    private func stableHash(_ data: Data) -> String {
        var hash: UInt64 = 1469598103934665603
        let step = max(1, data.count / 4096)
        var i = 0
        while i < data.count {
            hash ^= UInt64(data[i])
            hash &*= 1099511628211
            i += step
        }
        hash ^= UInt64(data.count)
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
        return nextFrame()
    }

    private func nextFrame() -> (Data, Int, Int, String) {
        lock.lock()
        defer { lock.unlock() }
        let frame = frames[index % frames.count]
        index += 1
        return frame
    }
}
