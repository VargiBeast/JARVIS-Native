import Foundation
import JARVISCore
#if os(macOS)
import AppKit
import ApplicationServices
#endif

/// Executes interpreted Mac tools. Irreversible steps are not run here;
/// the runtime asks for a spoken or typed confirmation first.
public actor MacAgentService {
    public init() {}

    public func run(_ step: AgentStep) async -> String {
        switch step.tool {
        case .openApp:
            return openApp(step.arguments["app"] ?? "")
        case .files:
            return files(step)
        case .shell:
            return shell(step.arguments["command"] ?? "")
        case .appleScript:
            return appleScript(step.arguments["source"] ?? "")
        case .shortcut:
            return shortcut(step.arguments["name"] ?? "")
        case .axClick:
            return click(step.arguments["label"] ?? "")
        case .axType:
            return typeText(step.arguments["text"] ?? "")
        case .browser:
            return browse(step.arguments["target"] ?? "")
        case .observe:
            return observe()
        default:
            return "That step is handled by the conversation runtime."
        }
    }

    private func openApp(_ name: String) -> String {
        #if os(macOS)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "No app name was given." }
        if let record = InstalledApps.resolveInstalled(trimmed) ?? InstalledApps.resolveInstalled(trimmed.capitalized) {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: record.bundleID) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
                return "Opened \(record.name)."
            }
        }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: trimmed) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            return "Opened \(trimmed)."
        }
        return "I could not find an installed app named \(trimmed)."
        #else
        return "App launch requires macOS."
        #endif
    }

    private func files(_ step: AgentStep) -> String {
        let query = step.arguments["query"] ?? ""
        let action = step.arguments["action"] ?? "find"
        let home = FileManager.default.homeDirectoryForCurrentUser
        if action == "find" {
            let matches = findFiles(query: query, under: home)
            if matches.isEmpty { return "No matching files found." }
            return "Found:\n" + matches.prefix(12).joined(separator: "\n")
        }
        guard let path = existingPath(query) else { return "I could not resolve that file." }
        do {
            if action == "delete" {
                try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
                return "Moved \(path) to Trash."
            }
            if action == "rename", let newName = step.arguments["name"], !newName.isEmpty {
                let dest = URL(fileURLWithPath: path).deletingLastPathComponent().appendingPathComponent(newName)
                try FileManager.default.moveItem(at: URL(fileURLWithPath: path), to: dest)
                return "Renamed to \(dest.path)."
            }
            return "File action \(action) is ready for \(path)."
        } catch {
            return error.localizedDescription
        }
    }

    private func findFiles(query: String, under root: URL) -> [String] {
        let needle = query.lowercased()
        guard let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]) else { return [] }
        var hits: [String] = []
        for case let url as URL in enumerator {
            if hits.count >= 20 { break }
            if url.lastPathComponent.lowercased().contains(needle) || needle.contains(url.lastPathComponent.lowercased()) {
                hits.append(url.path)
            }
        }
        return hits
    }

    private func existingPath(_ query: String) -> String? {
        if FileManager.default.fileExists(atPath: query) { return query }
        return findFiles(query: query, under: FileManager.default.homeDirectoryForCurrentUser).first
    }

    private func shell(_ command: String) -> String {
        runProcess("/bin/zsh", arguments: ["-lc", command])
    }

    private func appleScript(_ source: String) -> String {
        runProcess("/usr/bin/osascript", arguments: ["-e", source])
    }

    private func shortcut(_ name: String) -> String {
        runProcess("/usr/bin/shortcuts", arguments: ["run", name])
    }

    private func browse(_ target: String) -> String {
        #if os(macOS)
        let encoded = target.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? target
        let url: URL?
        if target.contains("http") {
            url = URL(string: target.split(separator: " ").last.map(String.init) ?? target)
        } else {
            url = URL(string: "https://www.google.com/search?q=\(encoded)")
        }
        guard let url else { return "I could not build that web address." }
        NSWorkspace.shared.open(url)
        return "Opened \(url.absoluteString)."
        #else
        return "Browser actions require macOS."
        #endif
    }

    private func observe() -> String {
        #if os(macOS)
        let app = NSWorkspace.shared.frontmostApplication
        return "Frontmost app: \(app?.localizedName ?? "unknown")."
        #else
        return "Observation requires macOS."
        #endif
    }

    private func click(_ label: String) -> String {
        #if os(macOS)
        guard AXIsProcessTrusted() else { return "Accessibility permission is required to click UI elements." }
        guard let app = NSWorkspace.shared.frontmostApplication else { return "No frontmost app." }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        if let element = findElement(label: label, in: root) {
            let result = AXUIElementPerformAction(element, kAXPressAction as CFString)
            return result == .success ? "Pressed \(label)." : "Found \(label) but could not press it."
        }
        return "No accessibility element labeled \(label)."
        #else
        return "UI control requires macOS."
        #endif
    }

    private func typeText(_ text: String) -> String {
        #if os(macOS)
        guard AXIsProcessTrusted() else { return "Accessibility permission is required to type." }
        for scalar in text.utf16 {
            var value = scalar
            guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else { continue }
            down.keyboardSetUnicodeString(stringLength: 1, unicodeString: &value)
            up.keyboardSetUnicodeString(stringLength: 1, unicodeString: &value)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
        return "Typed \(text.count) characters."
        #else
        return "Typing requires macOS."
        #endif
    }

    #if os(macOS)
    private func findElement(label: String, in element: AXUIElement, depth: Int = 0) -> AXUIElement? {
        guard depth < 12 else { return nil }
        var titleValue: AnyObject?
        AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &titleValue)
        if let title = titleValue as? String, title.localizedCaseInsensitiveContains(label) { return element }
        var childrenValue: AnyObject?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenValue)
        for child in (childrenValue as? [AXUIElement]) ?? [] {
            if let found = findElement(label: label, in: child, depth: depth + 1) { return found }
        }
        return nil
    }
    #endif

    private func runProcess(_ launchPath: String, arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        let output = Pipe()
        let error = Pipe()
        process.standardOutput = output
        process.standardError = error
        do {
            try process.run()
            process.waitUntilExit()
            let data = output.fileHandleForReading.readDataToEndOfFile() + error.fileHandleForReading.readDataToEndOfFile()
            let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if process.terminationStatus == 0 { return text.isEmpty ? "Done." : String(text.prefix(2000)) }
            return text.isEmpty ? "Command failed with status \(process.terminationStatus)." : String(text.prefix(2000))
        } catch {
            return error.localizedDescription
        }
    }
}
