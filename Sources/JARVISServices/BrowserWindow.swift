import AppKit
import JARVISCore

/// Opens a page in the browser the user named, or in the default one.
enum BrowserWindow {
    static func open(_ url: URL, in bundle: String?) async -> AgentOutcome {
        let named = bundle.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
        guard let browser = named ?? URL(string: "https://www.google.com").flatMap({ NSWorkspace.shared.urlForApplication(toOpen: $0) }) else { return .init("No browser is installed.", succeeded: false) }
        let options = NSWorkspace.OpenConfiguration()
        options.activates = true
        let problem: String? = await withCheckedContinuation { continuation in
            NSWorkspace.shared.open([url], withApplicationAt: browser, configuration: options) { app, error in
                continuation.resume(returning: app == nil || error != nil ? error?.localizedDescription ?? "The browser did not open the page." : nil)
            }
        }
        if let problem { return .init(problem, succeeded: false) }
        return .init("Opened it in the browser.")
    }
}
