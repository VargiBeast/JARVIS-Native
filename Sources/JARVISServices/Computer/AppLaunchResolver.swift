import AppKit
import Foundation
import JARVISCore

public enum AppLaunchResolver {
    /// Resolve a human app name or bundle id to a launchable bundle identifier.
    public static func bundleIdentifier(name: String?, bundleHint: String?) -> String? {
        if let bundleHint, !bundleHint.isEmpty {
            if NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleHint) != nil {
                return bundleHint
            }
        }
        guard let name, !name.isEmpty else { return nil }

        // Running apps first
        for app in NSWorkspace.shared.runningApplications {
            if let localized = app.localizedName?.lowercased(),
               localized == name.lowercased() || localized.contains(name.lowercased()),
               let bid = app.bundleIdentifier {
                return bid
            }
        }

        // Search /Applications and /System/Applications
        let roots = ["/Applications", "/System/Applications", "\(NSHomeDirectory())/Applications"]
        let fm = FileManager.default
        for root in roots {
            guard let items = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for item in items where item.hasSuffix(".app") {
                let appName = (item as NSString).deletingPathExtension
                if appName.lowercased() == name.lowercased()
                    || appName.lowercased().contains(name.lowercased())
                    || name.lowercased().contains(appName.lowercased()) {
                    let path = (root as NSString).appendingPathComponent(item)
                    if let bundle = Bundle(path: path)?.bundleIdentifier {
                        return bundle
                    }
                }
            }
        }
        return bundleHint
    }

    public static func activate(bundleID: String) throws {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
            _ = app.activate(options: [.activateIgnoringOtherApps])
            return
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            throw ComputerControlError.executionFailed("Application not found for \(bundleID)")
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        // Synchronous-style wait via semaphore is avoided; fire-and-forget launch.
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            if let error {
                JARVISLogger.error("App launch error: \(error.localizedDescription)")
            }
        }
        // Brief yield so activation can start
        Thread.sleep(forTimeInterval: 0.35)
    }
}
