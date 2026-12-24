import Foundation

/// Only numeric version tags emitted by the project's packaging workflow.
public struct ReleaseVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init?(_ value: String) {
        let version = value.hasPrefix("v") ? String(value.dropFirst()) : value
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } &&
                  ($0.count == 1 || $0.first != "0") }),
              let major = Int(parts[0]), let minor = Int(parts[1]), let patch = Int(parts[2]) else { return nil }
        self.major = major; self.minor = minor; self.patch = patch
    }

    public var description: String { "\(major).\(minor).\(patch)" }
    public static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

public enum ReleaseArchitecture: String, Sendable {
    case arm64, x86_64
    public static var current: Self {
        #if arch(arm64)
        return .arm64
        #else
        return .x86_64
        #endif
    }
}

public struct ReleaseArtifact: Equatable, Sendable {
    public let downloadURL: URL
    public let filename: String
    public let sha256: String
    public let bytes: Int64
}

public struct ReleaseUpdate: Equatable, Sendable {
    public let version: ReleaseVersion
    public let isPreview: Bool
    public let releaseURL: URL
    public let downloadURL: URL
    public let filename: String
    public let sha256: String
    public let bytes: Int64
    public let fullArchive: ReleaseArtifact?
    public let delta: ReleaseArtifact?
    /// What is new in every version since the installed one, newest first.
    public var notes: [ReleaseNotes] = []
    public var installer: ReleaseArtifact {
        .init(downloadURL: downloadURL, filename: filename, sha256: sha256, bytes: bytes)
    }
    public var preferred: ReleaseArtifact { delta ?? fullArchive ?? installer }
}

/// The updater trusts only this repository's versioned, digest-bearing
/// release assets. An arbitrary link in release notes or missing digest isn't enough.
public enum ReleaseUpdateCatalog {
    public static let feed = URL(string: "https://api.github.com/repos/VargiBeast/JARVIS-Native/releases?per_page=100")!
    public static let releasesPage = URL(string: "https://github.com/VargiBeast/JARVIS-Native/releases")!
    public static let maximumInstallerBytes: Int64 = 512 * 1024 * 1024

    private struct Release: Decodable {
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let body: String?
        let assets: [Asset]
    }
    private struct Asset: Decodable {
        let name: String
        let browser_download_url: String
        let digest: String?
        let size: Int64
    }

    public static func latest(from data: Data, installed: ReleaseVersion, architecture: ReleaseArchitecture,
                              includePreviews: Bool) throws -> ReleaseUpdate? {
        let releases = try JSONDecoder().decode([Release].self, from: data)
        var best: ReleaseUpdate?, notes: [(ReleaseVersion, ReleaseNotes)] = []
        for release in releases {
            guard !release.draft, includePreviews || !release.prerelease,
                  let version = ReleaseVersion(release.tag_name), release.tag_name == "v\(version)",
                  version > installed else { continue }
            notes.append((version, ReleaseNotes(version: version.description, body: release.body ?? "")))
            let filename = "JARVIS-\(version)-\(architecture.rawValue).dmg"
            let expectedURL = "\(releasesPage.absoluteString)/download/v\(version)/\(filename)"
            func artifact(_ filename: String) -> ReleaseArtifact? {
                let url = "\(releasesPage.absoluteString)/download/v\(version)/\(filename)"
                guard let asset = release.assets.first(where: { $0.name == filename && $0.browser_download_url == url }),
                      asset.size > 0, asset.size <= maximumInstallerBytes,
                      let digest = asset.digest, digest.hasPrefix("sha256:") else { return nil }
                let sha = String(digest.dropFirst(7)).lowercased()
                guard sha.utf8.count == 64, sha.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
                      let downloadURL = URL(string: url) else { return nil }
                return .init(downloadURL: downloadURL, filename: filename, sha256: sha, bytes: asset.size)
            }
            let archive = artifact("JARVIS-\(version)-\(architecture.rawValue).zip")
            let patch = artifact("JARVIS-\(version)-\(architecture.rawValue)-from-\(installed).delta.zip")
            let delta = patch.flatMap { p in (archive.map { p.bytes < $0.bytes } ?? false) ? p : nil }
            for asset in release.assets {
                guard asset.name == filename, asset.browser_download_url == expectedURL,
                      asset.size > 0, asset.size <= maximumInstallerBytes,
                      let digest = asset.digest, digest.hasPrefix("sha256:") else { continue }
                let sha = String(digest.dropFirst(7)).lowercased()
                guard sha.utf8.count == 64, sha.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
                      let downloadURL = URL(string: expectedURL),
                      let releaseURL = URL(string: "\(releasesPage.absoluteString)/tag/v\(version)") else { continue }
                let candidate = ReleaseUpdate(version: version, isPreview: release.prerelease, releaseURL: releaseURL,
                                              downloadURL: downloadURL, filename: filename, sha256: sha, bytes: asset.size,
                                              fullArchive: archive, delta: delta)
                if let old = best {
                    if candidate.version > old.version || (candidate.version == old.version && !candidate.isPreview && old.isPreview) {
                        best = candidate
                    }
                } else { best = candidate }
            }
        }
        if let newest = best?.version {
            best?.notes = notes.filter { $0.0 <= newest && !$0.1.lines.isEmpty }.sorted { $0.0 > $1.0 }.prefix(8).map(\.1)
        }
        return best
    }
}
