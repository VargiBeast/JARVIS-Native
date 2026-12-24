import Foundation
import JARVISCore

public enum NativeUpdateError: LocalizedError, Sendable {
    case unsupportedLocation, invalidBundle, invalidSignature, commandFailed(String)
    public var errorDescription: String? {
        switch self {
        case .unsupportedLocation: "Install JARVIS in a writable Applications folder to enable automatic installation."
        case .invalidBundle: "The installer did not contain the expected JARVIS application and version."
        case .invalidSignature: "The new application failed signature or signing-team validation."
        case .commandFailed(let detail): "Could not prepare update: \(detail)"
        }
    }
}

public struct PreparedNativeUpdate: Sendable {
    public let target: URL
    public let stage: URL
    public let token: String

    /// The helper stays outside both application bundles so it can replace the
    /// old bundle only after its process has exited.
    public func launchHelper() throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [stage.appendingPathComponent("install-update.sh").path,
                             target.path, stage.path, String(ProcessInfo.processInfo.processIdentifier), token]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }
}

public enum NativeUpdateInstaller {
    // Refuse arbitrary executable locations, aliases, translocated apps, and
    // development builds. Never request root or modify app data.
    public static func acceptsDestination(_ target: URL, home: URL) -> Bool {
        guard target.isFileURL, target.path == target.standardizedFileURL.path,
              target.lastPathComponent == "JARVIS.app" else { return false }
        let parent = target.deletingLastPathComponent().path
        return parent == "/Applications" || parent == home.appendingPathComponent("Applications").path
    }

    public static func canInstall(in target: URL = Bundle.main.bundleURL) -> Bool {
        let fm = FileManager.default
        return acceptsDestination(target, home: fm.homeDirectoryForCurrentUser)
            && target.resolvingSymlinksInPath().path == target.path
            && fm.isWritableFile(atPath: target.deletingLastPathComponent().path)
            && fm.isWritableFile(atPath: target.path)
            && fm.isReadableFile(atPath: target.appendingPathComponent("Contents/Resources/install-update.sh").path)
    }

    public static func prepare(installer: URL, release: ReleaseUpdate,
                               target: URL, artifact: ReleaseArtifact? = nil) throws -> PreparedNativeUpdate {
        guard canInstall(in: target) else { throw NativeUpdateError.unsupportedLocation }
        guard let installed = ReleaseVersion(JARVISIdentity.version), release.version > installed else {
            throw NativeUpdateError.invalidBundle
        }
        let artifact = artifact ?? release.installer
        guard [release.installer, release.fullArchive, release.delta].compactMap({ $0 }).contains(artifact) else {
            throw NativeUpdateError.invalidBundle
        }
        try GitHubUpdateService.validateInstaller(at: installer, expectedBytes: artifact.bytes, expectedSHA256: artifact.sha256)
        let manager = FileManager.default
        let token = UUID().uuidString
        let stage = target.deletingLastPathComponent().appendingPathComponent(".jarvis-update-\(token)", isDirectory: true)
        let mount = stage.appendingPathComponent("mount", isDirectory: true)
        let candidate = stage.appendingPathComponent("JARVIS.app", isDirectory: true)
        try manager.createDirectory(at: stage, withIntermediateDirectories: false,
                                    attributes: [.posixPermissions: 0o700])
        var mounted = false
        do {
            let team = try verifyBundle(target, version: installed.description)
            if artifact.filename.hasSuffix(".delta.zip") {
                let extracted = stage.appendingPathComponent("delta")
                try manager.createDirectory(at: extracted, withIntermediateDirectories: false)
                _ = try run("/usr/bin/ditto", ["-x", "-k", installer.path, extracted.path])
                _ = try run("/usr/bin/ditto", [target.path, candidate.path])
                try applyDelta(extracted: extracted, candidate: candidate, base: installed.description,
                               version: release.version.description)
            } else if artifact.filename.hasSuffix(".zip") {
                _ = try run("/usr/bin/ditto", ["-x", "-k", installer.path, stage.path])
            } else {
                try manager.createDirectory(at: mount, withIntermediateDirectories: false)
                _ = try run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path, installer.path])
                mounted = true
                let source = mount.appendingPathComponent("JARVIS.app", isDirectory: true)
                guard source.resolvingSymlinksInPath().path == source.path else { throw NativeUpdateError.invalidBundle }
                _ = try run("/usr/bin/ditto", [source.path, candidate.path])
            }
            guard candidate.resolvingSymlinksInPath().path == candidate.path else { throw NativeUpdateError.invalidBundle }
            let candidateTeam = try verifyBundle(candidate, version: release.version.description)
            guard team == "not set" || team == candidateTeam else { throw NativeUpdateError.invalidSignature }
            let details = try run("/usr/bin/codesign", ["-d", "-r-", target.path])
            if let line = details.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("designated => ") }) {
                let requirement = String(line.dropFirst("designated => ".count))
                // Ad-hoc DRs include the binary hash and change every build.
                // Certificate-based DRs stay stable and must match.
                if !requirement.contains("cdhash") {
                    _ = try run("/usr/bin/codesign", ["--verify", "--strict", "-R=" + requirement, candidate.path])
                }
            }
            if candidateTeam != "not set" {
                _ = try run("/usr/sbin/spctl", ["--assess", "--type", "execute", candidate.path])
            }
            let helper = target.appendingPathComponent("Contents/Resources/install-update.sh")
            try manager.copyItem(at: helper, to: stage.appendingPathComponent("install-update.sh"))
            try Data(release.version.description.utf8).write(to: stage.appendingPathComponent("expected-version"), options: .atomic)
            // The installer bytes were already digest-checked and the staged
            // bundle passed signature verification. Clear quarantine on the
            // replacement so an in-place update does not look like a new
            // download. The first install from a DMG still goes through Gatekeeper.
            _ = try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", candidate.path])
            guard try verifyBundle(candidate, version: release.version.description) == candidateTeam else {
                throw NativeUpdateError.invalidSignature
            }
            if mounted { _ = try run("/usr/bin/hdiutil", ["detach", mount.path]); mounted = false }
            return PreparedNativeUpdate(target: target, stage: stage, token: token)
        } catch {
            if mounted {
                if (try? run("/usr/bin/hdiutil", ["detach", mount.path])) != nil { mounted = false }
            }
            // Never recursively delete a mounted filesystem, even on failure.
            if !mounted {
                // rmdir fails if a mount remains or is nonempty. In that case
                // keep the directory and log rather than traversing a volume.
                if !manager.fileExists(atPath: mount.path) ||
                    (try? run("/bin/rmdir", [mount.path])) != nil {
                    try? manager.removeItem(at: stage)
                }
            }
            throw error
        }
    }

    private struct DeltaManifest: Decodable {
        let base: String
        let target: String
        let removed: [String]
        let changed: [String]
    }

    // A delta may modify only ordinary files within a private copy of the
    // installed bundle. The complete resulting bundle is signature-checked
    // before the helper can touch the live application.
    public static func applyDelta(extracted: URL, candidate: URL, base: String, version: String) throws {
        let fm = FileManager.default
        let manifestURL = extracted.appendingPathComponent("manifest.json")
        guard manifestURL.resolvingSymlinksInPath().path == manifestURL.path,
              let size = try manifestURL.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size > 0, size < 1024 * 1024 else { throw NativeUpdateError.invalidBundle }
        let manifest = try JSONDecoder().decode(DeltaManifest.self, from: Data(contentsOf: manifestURL))
        let paths = manifest.removed + manifest.changed
        guard manifest.base == base, manifest.target == version, paths.count <= 10000,
              Set(paths).count == paths.count, paths.allSatisfy({ path in
                  let components = path.split(separator: "/", omittingEmptySubsequences: false)
                  return components.first == "Contents" && components.count >= 2 &&
                      components.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\0") }
              }) else { throw NativeUpdateError.invalidBundle }
        func checked(_ root: URL, _ path: String) throws -> URL {
            let url = root.appendingPathComponent(path)
            guard url.resolvingSymlinksInPath().path == url.path else { throw NativeUpdateError.invalidBundle }
            return url
        }
        func regular(_ url: URL) throws {
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw NativeUpdateError.invalidBundle
            }
        }
        for path in manifest.removed {
            let file = try checked(candidate, path)
            try regular(file)
            try fm.removeItem(at: file)
        }
        let overlay = extracted.appendingPathComponent("files")
        for path in manifest.changed {
            let source = try checked(overlay, path), dest = try checked(candidate, path)
            try regular(source)
            if fm.fileExists(atPath: dest.path) { try regular(dest); try fm.removeItem(at: dest) }
            try fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            _ = try run("/usr/bin/ditto", [source.path, dest.path])
        }
    }

    /// Leftovers from updates that were interrupted. Only old folders with this updater's own names are touched.
    public static func cleanLeftovers(beside bundle: URL = Bundle.main.bundleURL, now: Date = .now) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        guard acceptsDestination(bundle, home: home) else { return }
        let parent = bundle.deletingLastPathComponent()
        for name in (try? FileManager.default.contentsOfDirectory(atPath: parent.path)) ?? [] where name.hasPrefix(".jarvis-update-") {
            let stage = parent.appendingPathComponent(name)
            guard UUID(uuidString: String(name.dropFirst(".jarvis-update-".count))) != nil,
                  let facts = try? FileManager.default.attributesOfItem(atPath: stage.path), facts[.type] as? FileAttributeType == .typeDirectory,
                  (facts[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(), let changed = facts[.modificationDate] as? Date, now.timeIntervalSince(changed) > 86_400,
                  !FileManager.default.fileExists(atPath: stage.appendingPathComponent("mount").path) else { continue }
            try? FileManager.default.removeItem(at: stage)
        }
    }

    /// Copies this app to Applications, where it can update itself. An older copy there goes to the Trash.
    public static func moveToApplications(from source: URL = Bundle.main.bundleURL) throws -> URL {
        let manager = FileManager.default
        let shared = URL(fileURLWithPath: "/Applications", isDirectory: true)
        let folder = manager.isWritableFile(atPath: shared.path) ? shared : manager.homeDirectoryForCurrentUser.appendingPathComponent("Applications", isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent("JARVIS.app")
        guard target.path != source.path else { return target }
        let fresh = folder.appendingPathComponent(".JARVIS-" + UUID().uuidString + ".app")
        do {
            _ = try run("/usr/bin/ditto", [source.path, fresh.path])
            _ = try verifyBundle(fresh, version: JARVISIdentity.version)
            if manager.fileExists(atPath: target.path) { try manager.trashItem(at: target, resultingItemURL: nil) }
            try manager.moveItem(at: fresh, to: target)
        } catch { try? manager.removeItem(at: fresh); throw error }
        return target
    }

    /// The replacement process writes a receipt after the application runtime
    /// starts; the helper keeps the old app until it sees this receipt.
    @discardableResult
    public static func confirmRelaunch(bundle: URL = Bundle.main.bundleURL,
                                       arguments: [String] = ProcessInfo.processInfo.arguments) -> Bool {
        guard let index = arguments.firstIndex(of: "--jarvis-update-token"),
              index + 1 < arguments.count,
              let uuid = UUID(uuidString: arguments[index + 1]),
              arguments[index + 1] == uuid.uuidString,
              acceptsDestination(bundle, home: FileManager.default.homeDirectoryForCurrentUser) else { return false }
        let stage = bundle.deletingLastPathComponent().appendingPathComponent(".jarvis-update-\(uuid.uuidString)")
        guard stage.resolvingSymlinksInPath().path == stage.path,
              let expected = try? String(contentsOf: stage.appendingPathComponent("expected-version"), encoding: .utf8),
              expected == JARVISIdentity.version else { return false }
        do {
            try Data("OK".utf8).write(to: stage.appendingPathComponent("launch-ok"), options: .atomic)
            return true
        } catch { return false }
    }

    private static func verifyBundle(_ bundle: URL, version: String) throws -> String {
        let plist = bundle.appendingPathComponent("Contents/Info.plist")
        let data = try Data(contentsOf: plist)
        guard let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == JARVISIdentity.bundleIdentifier,
              info["CFBundleShortVersionString"] as? String == version,
              info["CFBundleExecutable"] as? String == "JARVIS" else { throw NativeUpdateError.invalidBundle }
        let executable = bundle.appendingPathComponent("Contents/MacOS/JARVIS")
        // Our release workflow publishes thin 64-bit Mach-O executables.
        // Read the binary header directly so non-developers need no Xcode tools.
        let handle = try FileHandle(forReadingFrom: executable)
        defer { try? handle.close() }
        let header = Array(try handle.read(upToCount: 8) ?? Data())
        let cpu: [UInt8] = ReleaseArchitecture.current == .arm64 ? [0x0c, 0, 0, 1] : [0x07, 0, 0, 1]
        guard header == [0xcf, 0xfa, 0xed, 0xfe] + cpu else {
            throw NativeUpdateError.invalidBundle
        }
        _ = try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", bundle.path])
        let details = try run("/usr/bin/codesign", ["-d", "--verbose=4", bundle.path])
        guard let line = details.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("TeamIdentifier=") }) else {
            throw NativeUpdateError.invalidSignature
        }
        return String(line.dropFirst("TeamIdentifier=".count))
    }

    @discardableResult
    private static func run(_ executable: String, _ arguments: [String]) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let message = String(decoding: data, as: UTF8.self)
        guard process.terminationStatus == 0 else {
            throw NativeUpdateError.commandFailed(String(message.suffix(700)))
        }
        return message
    }
}
