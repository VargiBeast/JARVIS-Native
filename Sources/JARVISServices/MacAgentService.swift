import Foundation
import JARVISCore
#if os(macOS)
import AppKit
import ApplicationServices
#endif

/// Executes interpreted Mac tools. Irreversible steps are not run here;
/// the runtime asks for a spoken or typed confirmation first.
public actor MacAgentService {
    private let home: URL
    private let commandTimeout: TimeInterval

    public init(home: URL? = nil, commandTimeout: TimeInterval = 30) {
        self.home = home ?? FileManager.default.homeDirectoryForCurrentUser
        self.commandTimeout = commandTimeout
    }

    public func run(_ step: AgentStep) async -> AgentOutcome {
        switch step.tool {
        case .openApp:
            let name = step.arguments["app"] ?? ""
            return step.arguments["action"] == "quit" ? quitApp(name) : await openApp(name)
        case .files:
            return files(step)
        case .shell:
            return await runProcess("/bin/zsh", arguments: ["-lc", step.arguments["command"] ?? ""])
        case .appleScript:
            return await runProcess("/usr/bin/osascript", arguments: ["-e", step.arguments["source"] ?? ""])
        case .shortcut:
            return await runProcess("/usr/bin/shortcuts", arguments: ["run", step.arguments["name"] ?? ""])
        case .axClick:
            return click(step.arguments["label"] ?? "")
        case .axType:
            return typeText(step.arguments["text"] ?? "")
        case .browser:
            return browse(step.arguments["target"] ?? "")
        case .observe:
            return observe()
        case .webRead:
            return await WebReader.read(step.arguments["target"] ?? "")
        case .key:
            return pressKey(step.arguments["key"] ?? "")
        default:
            return .init("That step is handled by the conversation runtime.", succeeded: false)
        }
    }

    private func failure(_ message: String) -> AgentOutcome { .init(message, succeeded: false) }

    private func openApp(_ name: String) async -> AgentOutcome {
        #if os(macOS)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return failure("No app name was given.") }
        let record = InstalledApps.resolveInstalled(trimmed)
        let bundleID = record?.bundleID ?? trimmed
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            return failure("I could not find an installed app named \(trimmed).")
        }
        let title = record?.name ?? trimmed
        let wasRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
        // Wait for macOS to confirm the launch so a following step has a target.
        let launched: Bool = await withCheckedContinuation { continuation in
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { app, error in
                continuation.resume(returning: app != nil && error == nil)
            }
        }
        guard launched else { return failure("macOS could not open \(title).") }
        let undo = wasRunning ? nil : AgentRecovery.undo(for: .init(tool: .openApp, arguments: ["app": bundleID]))
        return .init("Opened \(title).", undo: undo)
        #else
        return failure("App launch requires macOS.")
        #endif
    }

    private func quitApp(_ bundleID: String) -> AgentOutcome {
        #if os(macOS)
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        guard let app = running.first else { return .init("That app is already closed.") }
        let title = app.localizedName ?? bundleID
        return app.terminate() ? .init("Asked \(title) to quit.") : failure("\(title) did not accept the quit request.")
        #else
        return failure("App control requires macOS.")
        #endif
    }

    // MARK: Files

    private func files(_ step: AgentStep) -> AgentOutcome {
        let query = (step.arguments["query"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let action = step.arguments["action"] ?? "find"
        guard !query.isEmpty else { return failure("No file name was given.") }
        if action == "find" {
            let matches = search(limit: 12) { $0.lowercased().contains(query.lowercased()) }.paths
            return matches.isEmpty ? .init("No matching files found.") : .init("Found:\n" + matches.joined(separator: "\n"))
        }
        if action == "restore" { return restore(step) }
        // Changes need one exact file. A similar name is never good enough.
        let path: String
        switch exactFile(query) {
        case .success(let found): path = found
        case .failure(let problem): return failure(problem.message)
        }
        let source = URL(fileURLWithPath: path)
        do {
            switch action {
            case "delete":
                var trashed: NSURL?
                try FileManager.default.trashItem(at: source, resultingItemURL: &trashed)
                let undo = (trashed?.path).map { AgentStep(tool: .files, arguments: ["query": $0, "action": "restore", "to": path]) }
                return .init("Moved \(path) to the Trash.", undo: undo)
            case "rename":
                guard let newName = step.arguments["name"], PersonalJob.safeFilename(newName) else {
                    return failure("Say the new name too, for example: rename report.pdf to final.pdf.")
                }
                let destination = source.deletingLastPathComponent().appendingPathComponent(newName)
                guard !FileManager.default.fileExists(atPath: destination.path) else { return failure("\(newName) already exists there. Nothing was changed.") }
                try FileManager.default.moveItem(at: source, to: destination)
                return .init("Renamed \(source.lastPathComponent) to \(newName).",
                             undo: AgentStep(tool: .files, arguments: ["query": destination.path, "action": "restore", "to": path]))
            default:
                return failure("I can find, rename or trash files, but not \(action) them.")
            }
        } catch {
            return failure(error.localizedDescription)
        }
    }

    private func restore(_ step: AgentStep) -> AgentOutcome {
        guard let from = step.arguments["query"], let to = step.arguments["to"] else { return failure("Nothing to restore.") }
        guard !FileManager.default.fileExists(atPath: to) else { return failure("\(to) already exists, so nothing was restored.") }
        do {
            try FileManager.default.moveItem(atPath: from, toPath: to)
            return .init("Restored \(to).")
        } catch { return failure(error.localizedDescription) }
    }

    private struct FileProblem: Error { let message: String }

    private func exactFile(_ query: String) -> Result<String, FileProblem> {
        let expanded = query.hasPrefix("~/") ? home.path + String(query.dropFirst(1)) : query
        if expanded.hasPrefix("/") {
            return FileManager.default.fileExists(atPath: expanded) ? .success(expanded) : .failure(.init(message: "There is no file at \(expanded)."))
        }
        let result = search(limit: 2) { $0.lowercased() == query.lowercased() }
        if result.paths.count > 1 {
            return .failure(.init(message: "Several files are named \(query). Give me the full path:\n" + result.paths.joined(separator: "\n")))
        }
        guard let only = result.paths.first else {
            return .failure(.init(message: "I could not find a file named exactly “\(query)”. Nothing was changed."))
        }
        guard result.complete else {
            return .failure(.init(message: "I could not check every folder, so give me the full path. I found \(only)."))
        }
        return .success(only)
    }

    /// Bounded walk of the visible home folder. Library and app bundles are skipped.
    private func search(limit: Int, matching: (String) -> Bool) -> (paths: [String], complete: Bool) {
        guard let enumerator = FileManager.default.enumerator(at: home, includingPropertiesForKeys: nil,
                                                              options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return ([], false) }
        let deadline = Date().addingTimeInterval(4)
        let library = home.appendingPathComponent("Library").path
        var hits: [String] = [], visited = 0
        while let url = enumerator.nextObject() as? URL {
            visited += 1
            if visited % 256 == 0, Task.isCancelled || Date() > deadline { return (hits, false) }
            if url.path == library || url.lastPathComponent == "node_modules" { enumerator.skipDescendants(); continue }
            if matching(url.lastPathComponent) {
                hits.append(url.path)
                if hits.count >= limit { return (hits, false) }
            }
        }
        return (hits, true)
    }

    // MARK: Screen

    private func browse(_ target: String) -> AgentOutcome {
        #if os(macOS)
        guard let url = BrowserTarget.url(for: target) else { return failure("I could not build that web address.") }
        return NSWorkspace.shared.open(url) ? .init("Opened \(url.absoluteString).") : failure("macOS could not open \(url.absoluteString).")
        #else
        return failure("Browser actions require macOS.")
        #endif
    }

    /// Reads visible labels and text from the front window. Password fields are never read.
    public func readScreen() -> ScreenContext? {
        #if os(macOS)
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        var context = ScreenContext(appName: app.localizedName ?? "Unknown app", bundleID: app.bundleIdentifier ?? "")
        guard AXIsProcessTrusted() else { return context }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        // Chromium builds its accessibility tree only when asked.
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetMessagingTimeout(root, 1)
        var focused: AnyObject?
        AXUIElementCopyAttributeValue(root, kAXFocusedWindowAttribute as CFString, &focused)
        guard let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return context }
        let window = focused as! AXUIElement
        context.windowTitle = text(window, kAXTitleAttribute) ?? ""
        guard ObserverPolicy.access(bundleID: context.bundleID, title: context.windowTitle) != .blocked else { return context }
        var visited = 0
        let deadline = Date().addingTimeInterval(1.2)
        collect(window, depth: 0, visited: &visited, deadline: deadline, into: &context.lines)
        return context
        #else
        return nil
        #endif
    }

    /// The address shown in the front browser window, if the browser shares it.
    public func frontPage() -> String? {
        #if os(macOS)
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let bundle = (app.bundleIdentifier ?? "").lowercased()
        guard ["safari", "chrome", "firefox", "edgemac", "brave", "thebrowser", "opera", "vivaldi"].contains(where: bundle.contains) else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.4)
        var focused: AnyObject?
        AXUIElementCopyAttributeValue(root, kAXFocusedWindowAttribute as CFString, &focused)
        guard let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        var visited = 0
        return address(focused as! AXUIElement, depth: 0, visited: &visited, deadline: Date().addingTimeInterval(0.4))
        #else
        return nil
        #endif
    }

    /// App and window name only, cheap enough to poll.
    public func frontWindow() -> ScreenContext? {
        #if os(macOS)
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        var context = ScreenContext(appName: app.localizedName ?? "Unknown app", bundleID: app.bundleIdentifier ?? "")
        guard AXIsProcessTrusted() else { return context }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.4)
        var focused: AnyObject?
        AXUIElementCopyAttributeValue(root, kAXFocusedWindowAttribute as CFString, &focused)
        if let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() { context.windowTitle = text(focused as! AXUIElement, kAXTitleAttribute) ?? "" }
        return context
        #else
        return nil
        #endif
    }

    #if os(macOS)
    private func text(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: AnyObject?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return String(text.replacingOccurrences(of: "\n", with: " ").prefix(160))
    }

    private func address(_ element: AXUIElement, depth: Int, visited: inout Int, deadline: Date) -> String? {
        guard depth < 25, visited < 800, Date() < deadline else { return nil }
        visited += 1
        if text(element, kAXRoleAttribute) == "AXWebArea" {
            var value: AnyObject?
            AXUIElementCopyAttributeValue(element, "AXURL" as CFString, &value)
            return (value as? URL)?.absoluteString ?? value as? String
        }
        var children: AnyObject?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
        for child in (children as? [AXUIElement]) ?? [] {
            if let found = address(child, depth: depth + 1, visited: &visited, deadline: deadline) { return found }
        }
        return nil
    }

    private func collect(_ element: AXUIElement, depth: Int, visited: inout Int, deadline: Date, into lines: inout [String]) {
        guard depth < 45, visited < 3000, lines.count < 160, Date() < deadline else { return }
        visited += 1
        let role = text(element, kAXRoleAttribute) ?? ""
        if text(element, kAXSubroleAttribute) == "AXSecureTextField" { return }
        let label = text(element, kAXTitleAttribute) ?? text(element, kAXDescriptionAttribute)
        switch role {
        case "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXTab":
            if let label { lines.append("[\(role.dropFirst(2))] \(label)") }
        case "AXTextField", "AXTextArea", "AXComboBox":
            // The field's name, not what the user typed in it.
            lines.append("[Field] \(label ?? "unnamed")")
        case "AXStaticText", "AXHeading":
            if let content = text(element, kAXValueAttribute) ?? label, lines.last != content { lines.append(content) }
        default: break
        }
        var children: AnyObject?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
        for child in (children as? [AXUIElement]) ?? [] { collect(child, depth: depth + 1, visited: &visited, deadline: deadline, into: &lines) }
    }
    #endif

    private func observe() -> AgentOutcome {
        guard let screen = readScreen() else { return failure("I could not read the front window.") }
        if ObserverPolicy.access(bundleID: screen.bundleID, title: screen.windowTitle) == .blocked {
            return failure("That window looks private, so I don't read it.")
        }
        if screen.lines.isEmpty && screen.windowTitle.isEmpty { return failure("\(screen.appName) is in front, but I can't read it. Accessibility permission may be missing.") }
        return .init(screen.summary())
    }

    private func pressKey(_ name: String) -> AgentOutcome {
        #if os(macOS)
        let codes: [String: CGKeyCode] = ["return": 36, "enter": 36, "tab": 48, "space": 49, "escape": 53, "left": 123, "right": 124, "down": 125, "up": 126]
        guard let code = codes[name.lowercased()] else { return failure("I can't press the key \(name).") }
        guard AXIsProcessTrusted() else { return failure("Accessibility permission is required to press keys.") }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false) else { return failure("The key press failed.") }
        down.post(tap: .cghidEventTap); up.post(tap: .cghidEventTap)
        return .init("Pressed \(name).")
        #else
        return failure("Key presses require macOS.")
        #endif
    }

    /// Where a control is, for the Ghost Mode preview. It does not press anything.
    public func locate(_ label: String) -> CGRect? {
        #if os(macOS)
        guard !label.isEmpty, AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication else { return nil }
        var partial: [AXUIElement] = [], visited = 0
        let exact = findElement(label: label, in: AXUIElementCreateApplication(app.processIdentifier), depth: 0, visited: &visited, partial: &partial)
        guard let element = exact ?? (partial.count == 1 ? partial[0] : nil) else { return nil }
        var positionValue: AnyObject?, sizeValue: AnyObject?
        AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &positionValue)
        AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeValue)
        guard let positionValue, let sizeValue, CFGetTypeID(positionValue) == AXValueGetTypeID(), CFGetTypeID(sizeValue) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &point), AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: point, size: size)
        #else
        return nil
        #endif
    }

    private func click(_ raw: String) -> AgentOutcome {
        #if os(macOS)
        // Models copy the mark from the screen text along with the name.
        let label = raw.replacingOccurrences(of: #"^\s*\[[A-Za-z ]+\]\s*"#, with: "", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " \"“”"))
        guard !label.isEmpty else { return failure("No control name was given.") }
        guard AXIsProcessTrusted() else { return failure("Accessibility permission is required to click UI elements.") }
        guard let app = NSWorkspace.shared.frontmostApplication else { return failure("No frontmost app.") }
        var partial: [AXUIElement] = [], visited = 0
        let root = AXUIElementCreateApplication(app.processIdentifier)
        let exact = findElement(label: label, in: root, depth: 0, visited: &visited, partial: &partial)
        // "Save" must not press "Don't Save": a partial match counts only when it is the only one.
        guard let element = exact ?? (partial.count == 1 ? partial[0] : nil) else {
            return failure(partial.isEmpty ? "No control labeled \(label)." : "Several controls match \(label). Say the full label.")
        }
        return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
            ? .init("Pressed \(label).") : failure("Found \(label) but could not press it.")
        #else
        return failure("UI control requires macOS.")
        #endif
    }

    // MARK: Drawing with the mouse

    #if os(macOS)
    private func page(_ element: AXUIElement, depth: Int, visited: inout Int) -> AXUIElement? {
        guard depth < 25, visited < 900 else { return nil }
        visited += 1
        if text(element, kAXRoleAttribute) == "AXWebArea" { return element }
        var children: AnyObject?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
        for child in (children as? [AXUIElement]) ?? [] { if let found = page(child, depth: depth + 1, visited: &visited) { return found } }
        return nil
    }
    /// Where the web page is on the screen, without the browser's own bars.
    private func pageFrame(_ app: NSRunningApplication) -> CGRect? {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetMessagingTimeout(root, 1)
        var focused: AnyObject?
        AXUIElementCopyAttributeValue(root, kAXFocusedWindowAttribute as CFString, &focused)
        guard let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        var visited = 0
        guard let area = page(focused as! AXUIElement, depth: 0, visited: &visited) else { return nil }
        var position: AnyObject?, extent: AnyObject?
        AXUIElementCopyAttributeValue(area, kAXPositionAttribute as CFString, &position)
        AXUIElementCopyAttributeValue(area, kAXSizeAttribute as CFString, &extent)
        guard let position, let extent, CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(extent) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point), AXValueGetValue(extent as! AXValue, .cgSize, &size), size.width > 300, size.height > 250 else { return nil }
        return CGRect(origin: point, size: size)
    }
    private func tap(_ key: CGKeyCode) {
        CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true)?.post(tap: .cghidEventTap)
        CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: false)?.post(tap: .cghidEventTap)
    }
    #endif

    /// Draws pen lines on a website the user asked for. It stops at once when the user takes the mouse, another window comes in front or the task is cancelled.
    public func sketch(_ lines: [VectorPath.Line], site host: String, browser: String?) async -> AgentOutcome {
        #if os(macOS)
        guard AXIsProcessTrusted() else { return failure("I need Accessibility permission to draw with the mouse. Turn JARVIS on in System Settings → Privacy & Security → Accessibility.") }
        guard let url = URL(string: "https://" + host), WebAddress.isPublic(url) else { return failure("I can't draw on \(host).") }
        let opened = await BrowserWindow.open(url, in: browser)
        guard opened.succeeded else { return opened }
        let browsers = ["safari", "chrome", "firefox", "edgemac", "brave", "thebrowser", "opera", "vivaldi"]
        var frame: CGRect?, app: NSRunningApplication?, steady = 0
        for _ in 0..<60 {
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return failure("Stopped.") }
            guard let front = NSWorkspace.shared.frontmostApplication, browsers.contains(where: (front.bundleIdentifier ?? "").lowercased().contains) else { steady = 0; continue }
            // The right page has to be there, not whatever was open before.
            guard let now = pageFrame(front), frontPage()?.lowercased().contains(host.lowercased()) != false else { steady = 0; continue }
            steady = now == frame ? steady + 1 : 0
            frame = now; app = front
            if steady >= 8 { break }
        }
        guard let app, steady >= 8 else { return failure("I opened \(host), but I couldn't find its drawing area.") }
        if host.contains("canvas.apps.chrome") {
            for label in ["New drawing", "New Drawing", "Ny tegning"] where click(label).succeeded { break }
        } else if host.contains("excalidraw") {
            // The pen.
            tap(53); try? await Task.sleep(for: .milliseconds(150)); tap(35)
        }
        do { try await Task.sleep(for: .milliseconds(700)) } catch { return failure("Stopped.") }
        guard let area = pageFrame(app) else { return failure("The drawing area went away.") }
        let side = min(area.width, area.height) * 0.68, corner = CGPoint(x: area.midX - side / 2, y: area.midY - side / 2 + area.height * 0.02), scale = side / CGFloat(Picture.side)
        func place(_ p: SIMD2<Double>) -> CGPoint { CGPoint(x: corner.x + CGFloat(p.x) * scale, y: corner.y + CGFloat(p.y) * scale) }
        func send(_ type: CGEventType, _ point: CGPoint) { CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap) }
        var drawn = 0
        for line in lines {
            guard let first = line.points.first else { continue }
            if Task.isCancelled { return failure("Stopped after \(drawn) lines.") }
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier else { return failure("Another window came in front, so I stopped after \(drawn) lines.") }
            send(.mouseMoved, place(first))
            try? await Task.sleep(for: .milliseconds(12))
            send(.leftMouseDown, place(first))
            var last = place(first), away = 0
            // Even steps, so a long straight line is drawn and not jumped.
            var way: [CGPoint] = []
            for (a, b) in zip(line.points, line.points.dropFirst()) {
                let from = place(a), to = place(b), count = max(1, Int((hypot(to.x - from.x, to.y - from.y) / 9).rounded(.up)))
                for i in 1...count { way.append(CGPoint(x: from.x + (to.x - from.x) * CGFloat(i) / CGFloat(count), y: from.y + (to.y - from.y) * CGFloat(i) / CGFloat(count))) }
            }
            for (index, next) in way.enumerated() {
                guard hypot(next.x - last.x, next.y - last.y) >= 3 || index == way.count - 1 else { continue }
                send(.leftMouseDragged, next)
                try? await Task.sleep(for: .milliseconds(5))
                // The pointer is somewhere else only if a hand moved it.
                if let real = CGEvent(source: nil)?.location, hypot(real.x - next.x, real.y - next.y) > 70 { away += 1 } else { away = 0 }
                if away >= 3 { break }
                last = next
                if Task.isCancelled { break }
            }
            send(.leftMouseUp, last)
            if away >= 3 { return failure("You took the mouse, so I stopped after \(drawn) lines.") }
            drawn += 1
            try? await Task.sleep(for: .milliseconds(18))
        }
        return .init("Drew \(drawn) lines on \(host).")
        #else
        return failure("Drawing with the mouse requires macOS.")
        #endif
    }

    private func typeText(_ text: String) -> AgentOutcome {
        #if os(macOS)
        guard AXIsProcessTrusted() else { return failure("Accessibility permission is required to type.") }
        // One event per visible character keeps emoji and accents intact.
        for character in text {
            let units = Array(String(character).utf16)
            guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true),
                  let up = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) else { return failure("Typing was interrupted.") }
            down.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            up.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
        return .init("Typed \(text.count) characters.")
        #else
        return failure("Typing requires macOS.")
        #endif
    }

    #if os(macOS)
    private func findElement(label: String, in element: AXUIElement, depth: Int, visited: inout Int, partial: inout [AXUIElement]) -> AXUIElement? {
        guard depth < 45, visited < 5000 else { return nil }
        visited += 1
        for attribute in [kAXTitleAttribute, kAXDescriptionAttribute] {
            var value: AnyObject?
            AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
            guard depth > 0, let text = value as? String, !text.isEmpty else { continue }
            if text.caseInsensitiveCompare(label) == .orderedSame { return element }
            if text.localizedCaseInsensitiveContains(label) { partial.append(element); break }
        }
        var children: AnyObject?
        AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children)
        for child in (children as? [AXUIElement]) ?? [] {
            if let found = findElement(label: label, in: child, depth: depth + 1, visited: &visited, partial: &partial) { return found }
        }
        return nil
    }
    #endif

    /// Output goes to a private file, so a chatty command cannot fill a pipe and hang.
    private func runProcess(_ launchPath: String, arguments: [String]) async -> AgentOutcome {
        guard arguments.last?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else { return failure("Nothing to run.") }
        let log = FileManager.default.temporaryDirectory.appendingPathComponent("jarvis-run-" + UUID().uuidString)
        guard FileManager.default.createFile(atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600]),
              let output = try? FileHandle(forWritingTo: log) else { return failure("Could not prepare the command.") }
        defer { try? output.close(); try? FileManager.default.removeItem(at: log) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = output
        do { try process.run() } catch { return failure(error.localizedDescription) }
        let deadline = Date().addingTimeInterval(commandTimeout)
        while process.isRunning {
            if Task.isCancelled || Date() > deadline {
                process.terminate()
                return failure(Task.isCancelled ? "Stopped." : "Stopped after \(Int(commandTimeout)) seconds.")
            }
            try? await Task.sleep(for: .milliseconds(40))
        }
        let reader = try? FileHandle(forReadingFrom: log)
        let data = (try? reader?.read(upToCount: 8000)) ?? nil
        try? reader?.close()
        let text = String(decoding: data ?? Data(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if process.terminationStatus == 0 { return .init(text.isEmpty ? "Done." : String(text.prefix(2000))) }
        return failure(text.isEmpty ? "Command failed with status \(process.terminationStatus)." : String(text.prefix(2000)))
    }
}
