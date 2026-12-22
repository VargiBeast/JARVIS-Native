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
                               target: URL) throws -> PreparedNativeUpdate {
        guard canInstall(in: target) else { throw NativeUpdateError.unsupportedLocation }
        guard let installed = ReleaseVersion(JARVISIdentity.version), release.version > installed else {
            throw NativeUpdateError.invalidBundle
        }
        try GitHubUpdateService.validateInstaller(at: installer, expectedBytes: release.bytes, expectedSHA256: release.sha256)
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
            try manager.createDirectory(at: mount, withIntermediateDirectories: false)
            _ = try run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path, installer.path])
            mounted = true
            let source = mount.appendingPathComponent("JARVIS.app", isDirectory: true)
            guard source.resolvingSymlinksInPath().path == source.path else { throw NativeUpdateError.invalidBundle }
            let candidateTeam = try verifyBundle(source, version: release.version.description)
            guard team == "not set" || team == candidateTeam else { throw NativeUpdateError.invalidSignature }
            let helper = target.appendingPathComponent("Contents/Resources/install-update.sh")
            try manager.copyItem(at: helper, to: stage.appendingPathComponent("install-update.sh"))
            try Data(release.version.description.utf8).write(to: stage.appendingPathComponent("expected-version"), options: .atomic)
            _ = try run("/usr/bin/ditto", [source.path, candidate.path])
            // Keep the Internet quarantine on the staged app. Never strip it.
            let existing = try candidate.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties
            if existing == nil || existing?.isEmpty == true {
                var url = candidate
                var values = URLResourceValues()
                values.quarantineProperties = [
                    "LSQuarantineType": "LSQuarantineTypeOtherDownload",
                    "LSQuarantineAgentName": "JARVIS",
                    "LSQuarantineDataURL": release.downloadURL,
                    "LSQuarantineTimeStamp": Date()
                ]
                try url.setResourceValues(values)
            }
            guard try verifyBundle(candidate, version: release.version.description) == candidateTeam else {
                throw NativeUpdateError.invalidSignature
            }
            _ = try run("/usr/bin/hdiutil", ["detach", mount.path])
            mounted = false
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

    /// The replacement process writes a receipt after the application runtime
    /// starts; the helper keeps the old app until it sees this receipt.
    public static func confirmRelaunch(bundle: URL = Bundle.main.bundleURL,
                                       arguments: [String] = ProcessInfo.processInfo.arguments) {
        guard let index = arguments.firstIndex(of: "--jarvis-update-token"),
              index + 1 < arguments.count,
              let uuid = UUID(uuidString: arguments[index + 1]),
              arguments[index + 1] == uuid.uuidString,
              acceptsDestination(bundle, home: FileManager.default.homeDirectoryForCurrentUser) else { return }
        let stage = bundle.deletingLastPathComponent().appendingPathComponent(".jarvis-update-\(uuid.uuidString)")
        guard stage.resolvingSymlinksInPath().path == stage.path,
              let expected = try? String(contentsOf: stage.appendingPathComponent("expected-version"), encoding: .utf8),
              expected == JARVISIdentity.version else { return }
        try? Data("OK".utf8).write(to: stage.appendingPathComponent("launch-ok"), options: .atomic)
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
