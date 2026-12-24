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
        configuration.waitsForConnectivity = false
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

    /// Private downloads that passed their check, so nothing is fetched twice.
    private static var cache: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("com.jarvis.native/Updates", isDirectory: true)
    }
    /// The file from an earlier download, if it is still complete and correct.
    public static func cached(_ artifact: ReleaseArtifact) -> URL? {
        guard let file = cache?.appendingPathComponent(artifact.filename), FileManager.default.fileExists(atPath: file.path) else { return nil }
        if (try? validateInstaller(at: file, expectedBytes: artifact.bytes, expectedSHA256: artifact.sha256)) != nil { return file }
        try? FileManager.default.removeItem(at: file)
        return nil
    }
    /// Removes private downloads except the ones named.
    public static func cleanCache(keeping names: Set<String> = []) {
        guard let cache, let files = try? FileManager.default.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil) else { return }
        for file in files where !names.contains(file.lastPathComponent) { try? FileManager.default.removeItem(at: file) }
    }

    /// `quiet` downloads stay off phone hotspots and Low Data Mode.
    public func download(_ artifact: ReleaseArtifact,
                         privateCache: Bool = true, quiet: Bool = false,
                         progress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }) async throws -> URL {
        if privateCache, let ready = Self.cached(artifact) { progress(artifact.bytes, artifact.bytes); return ready }
        var request = URLRequest(url: artifact.downloadURL)
        request.setValue("JARVIS-Native-Update", forHTTPHeaderField: "User-Agent")
        request.allowsExpensiveNetworkAccess = !quiet; request.allowsConstrainedNetworkAccess = !quiet
        var resume: Data?, attempt = 0
        var temporary: URL, response: URLResponse
        while true {
            attempt += 1
            do {
                (temporary, response) = try await UpdateTransfer(expected: artifact.bytes, progress: progress).run(request, resume: resume)
                break
            } catch {
                // A short break in the connection continues where it stopped.
                try Task.checkCancellation()
                let known = error as? URLError
                guard attempt < 4, let known, known.code != .cancelled, known.code != .dataLengthExceedsMaximum else { throw error }
                resume = known.downloadTaskResumeData
                try await Task.sleep(for: .seconds(attempt * 2))
            }
        }
        defer { try? FileManager.default.removeItem(at: temporary) }
        try Self.validate(response, hosts: ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com", "github-releases.githubusercontent.com"], resumed: resume != nil)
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

    private static func validate(_ response: URLResponse, hosts: Set<String>, resumed: Bool = false) throws {
        guard let http = response as? HTTPURLResponse, let url = http.url,
              url.scheme == "https", let host = url.host, hosts.contains(host) else { throw UpdateDownloadError.invalidResponse }
        guard http.statusCode == 200 || resumed && http.statusCode == 206 else { throw UpdateDownloadError.serviceStatus(http.statusCode) }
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

/// One download with a delegate of its own. The async download call does not report progress, so this does.
private final class UpdateTransfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let expected: Int64
    private let progress: @Sendable (Int64, Int64) -> Void
    private let lock = NSLock()
    private var waiting: CheckedContinuation<(URL, URLResponse), Error>?
    private var file: Result<URL, Error>?
    private var tooLarge = false

    init(expected: Int64, progress: @escaping @Sendable (Int64, Int64) -> Void) {
        self.expected = expected
        self.progress = progress
    }
    func run(_ request: URLRequest, resume: Data?) async throws -> (URL, URLResponse) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 45
        // Slow lines get an hour. A stalled one ends after 45 seconds without data.
        configuration.timeoutIntervalForResource = 3600
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = resume.map { session.downloadTask(withResumeData: $0) } ?? session.downloadTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.withLock { waiting = continuation }
                task.resume()
            }
        } onCancel: { task.cancel() }
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesWritten > expected { lock.withLock { tooLarge = true }; downloadTask.cancel(); return }
        progress(totalBytesWritten, expected)
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // The file disappears when this returns.
        let kept = FileManager.default.temporaryDirectory.appendingPathComponent("jarvis-update-" + UUID().uuidString)
        let result = Result { try FileManager.default.moveItem(at: location, to: kept); return kept }
        lock.withLock { file = result }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (continuation, file, tooLarge) = lock.withLock { () -> (CheckedContinuation<(URL, URLResponse), Error>?, Result<URL, Error>?, Bool) in
            defer { waiting = nil }
            return (waiting, self.file, self.tooLarge)
        }
        if tooLarge { continuation?.resume(throwing: UpdateDownloadError.invalidSize); return }
        if let error { continuation?.resume(throwing: error); return }
        guard let response = task.response, let file else { continuation?.resume(throwing: UpdateDownloadError.invalidResponse); return }
        continuation?.resume(with: file.map { ($0, response) })
    }
}
