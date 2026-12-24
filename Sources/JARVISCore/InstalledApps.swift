import Foundation
#if os(macOS)
import AppKit
#endif

public struct InstalledAppRecord: Equatable, Sendable {
    public let name: String
    public let bundleID: String
    public init(name: String, bundleID: String) { self.name = name; self.bundleID = bundleID }
}

public enum InstalledApps {
    public static func resolve(_ target: String, in apps: [InstalledAppRecord], defaultBrowser: String? = nil) -> InstalledAppRecord? {
        var query = target.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, query.count < 160 else { return nil }
        if ["browser", "my browser", "the browser", "web browser"].contains(query), let defaultBrowser { query = defaultBrowser.lowercased() }
        if query.hasPrefix("canvas.apps.") { query = String(query.dropFirst("canvas.apps.".count)) }
        // Resolve only actual exact installed metadata, not a fuzzy guessed app.
        let short = ["chrome": "google chrome", "vscode": "visual studio code", "vs code": "visual studio code", "word": "microsoft word", "excel": "microsoft excel", "powerpoint": "microsoft powerpoint",
                     "outlook": "microsoft outlook", "teams": "microsoft teams", "edge": "microsoft edge", "brave": "brave browser", "settings": "system settings", "system preferences": "system settings", "zoom": "zoom.us",
                     "innstillinger": "system settings", "systeminnstillinger": "system settings", "notater": "notes", "kalkulator": "calculator", "bilder": "photos", "meldinger": "messages", "musikk": "music",
                     "kart": "maps", "påminnelser": "reminders", "forhåndsvisning": "preview", "klokke": "clock", "aktivitetsmonitor": "activity monitor", "podkaster": "podcasts"]
        if let full = short[query], !apps.contains(where: { $0.name.lowercased() == query }) { query = full }
        let hits = apps.filter { $0.name.lowercased() == query || $0.bundleID.lowercased() == query ||
            ($0.name.lowercased() == "google chrome" && query == "chrome") }
        let ids = Set(hits.map(\.bundleID))
        return ids.count == 1 ? hits.first : nil
    }
    public static func resolveInstalled(_ target: String) -> InstalledAppRecord? {
        #if os(macOS)
        let roots = ["/Applications", "/System/Applications", "/System/Library/CoreServices", NSHomeDirectory() + "/Applications"]
        var apps: [InstalledAppRecord] = []
        for root in roots {
            guard let enumerator = FileManager.default.enumerator(at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in enumerator where url.pathExtension.lowercased() == "app" {
                enumerator.skipDescendants()
                guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { continue }
                let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ??
                    bundle.object(forInfoDictionaryKey: "CFBundleName") as? String ?? url.deletingPathExtension().lastPathComponent
                apps.append(.init(name: name, bundleID: id))
                let fileName = url.deletingPathExtension().lastPathComponent
                if fileName != name { apps.append(.init(name: fileName, bundleID: id)) }
            }
        }
        let browser = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!)
            .flatMap { Bundle(url: $0)?.bundleIdentifier }
        return resolve(target, in: apps, defaultBrowser: browser)
        #else
        return nil
        #endif
    }
}
