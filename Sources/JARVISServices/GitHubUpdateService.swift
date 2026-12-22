import Foundation
import CryptoKit
import JARVISCore

public enum UpdateDownloadError: LocalizedError, Sendable {
    case invalidVersion, invalidResponse, serviceStatus(Int), invalidSize, digestMismatch, downloadsUnavailable
    public var errorDescription: String? {
        switch self {
        case .invalidVersion: "The installed JARVIS version is invalid."
        case .invalidResponse: "GitHub returned an unexpected update response."
        case .serviceStatus(let code): "GitHub update request failed (HTTP \(code)). Try again later."
        case .invalidSize: "Installer size did not match GitHub's release metadata."
        case .digestMismatch: "Installer checksum did not match. The download was not opened."
        case .downloadsUnavailable: "The Downloads folder could not be located."
        }
    }
}

/// No credentials, model data, chat history or device details are sent.
/// Installers are verified before being placed in Downloads. Installation is
/// a separate, explicitly requested operation.
public struct GitHubUpdateService: Sendable {
    private let session: URLSession
    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 45
        configuration.timeoutIntervalForResource = 600
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        session = URLSession(configuration: configuration)
    }

    public func latest(installed: String = JARVISIdentity.version, architecture: ReleaseArchitecture = .current,
                       includePreviews: Bool) async throws -> ReleaseUpdate? {
        guard let installed = ReleaseVersion(installed) else { throw UpdateDownloadError.invalidVersion }
        var request = URLRequest(url: ReleaseUpdateCatalog.feed)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("JARVIS-Native-Update", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        try Self.validate(response, hosts: ["api.github.com"])
        guard data.count <= 8 * 1024 * 1024 else { throw UpdateDownloadError.invalidResponse }
        try Task.checkCancellation()
        return try ReleaseUpdateCatalog.latest(from: data, installed: installed, architecture: architecture, includePreviews: includePreviews)
    }

    public func download(_ artifact: ReleaseArtifact,
                         privateCache: Bool = true,
                         progress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }) async throws -> URL {
        var request = URLRequest(url: artifact.downloadURL)
        request.setValue("JARVIS-Native-Update", forHTTPHeaderField: "User-Agent")
        let delegate = UpdateTransferDelegate(expected: artifact.bytes, progress: progress)
        let (temporary, response) = try await session.download(for: request, delegate: delegate)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try Self.validate(response, hosts: ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com", "github-releases.githubusercontent.com"])
        try Task.checkCancellation()
        try Self.validateInstaller(at: temporary, expectedBytes: artifact.bytes, expectedSHA256: artifact.sha256)
        try Task.checkCancellation()

        let manager = FileManager.default
        guard let base = manager.urls(for: privateCache ? .cachesDirectory : .downloadsDirectory, in: .userDomainMask).first else {
            throw UpdateDownloadError.downloadsUnavailable
        }
        let downloads = privateCache ? base.appendingPathComponent("com.jarvis.native/Updates", isDirectory: true) : base
        try manager.createDirectory(at: downloads, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var destination = downloads.appendingPathComponent(artifact.filename)
        // Never overwrite or delete a user's existing download.
        if manager.fileExists(atPath: destination.path) {
            destination = downloads.appendingPathComponent("\(UUID().uuidString)-\(artifact.filename)")
        }
        try manager.moveItem(at: temporary, to: destination)
        do {
            // Preserve existing quarantine information, or explicitly mark the
            // verified installer as an Internet download. Never bypass Gatekeeper.
            let existing = try destination.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties
            if existing == nil || existing?.isEmpty == true {
                var quarantine = URLResourceValues()
                quarantine.quarantineProperties = [
                    "LSQuarantineType": "LSQuarantineTypeOtherDownload",
                    "LSQuarantineAgentName": "JARVIS",
                    "LSQuarantineDataURL": artifact.downloadURL,
                    "LSQuarantineTimeStamp": Date()
                ]
                try destination.setResourceValues(quarantine)
            }
            try Task.checkCancellation()
            progress(artifact.bytes, artifact.bytes)
            return destination
        } catch {
            try? manager.removeItem(at: destination)
            throw error
        }
    }

    private static func validate(_ response: URLResponse, hosts: Set<String>) throws {
        guard let http = response as? HTTPURLResponse, let url = http.url,
              url.scheme == "https", let host = url.host, hosts.contains(host) else { throw UpdateDownloadError.invalidResponse }
        guard http.statusCode == 200 else { throw UpdateDownloadError.serviceStatus(http.statusCode) }
    }

    /// Streaming verification avoids allocating the entire installer in memory.
    public static func validateInstaller(at url: URL, expectedBytes: Int64, expectedSHA256: String) throws {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard expectedBytes > 0, expectedBytes <= ReleaseUpdateCatalog.maximumInstallerBytes,
              (attributes[.size] as? NSNumber)?.int64Value == expectedBytes else { throw UpdateDownloadError.invalidSize }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            try Task.checkCancellation()
            hasher.update(data: chunk)
        }
        let actual = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        guard actual == expectedSHA256 else { throw UpdateDownloadError.digestMismatch }
    }
}

private final class UpdateTransferDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let expected: Int64
    private let progress: @Sendable (Int64, Int64) -> Void

    init(expected: Int64, progress: @escaping @Sendable (Int64, Int64) -> Void) {
        self.expected = expected
        self.progress = progress
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > expected {
            downloadTask.cancel()
            return
        }
        progress(totalBytesWritten, expected)
    }
    // URLSession's async download API owns the temporary file.
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
}
