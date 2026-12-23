import AppKit
import Combine
import JARVISCore
import JARVISServices

/// The second brain: notices what is going on and writes short notes for the main
/// AI. It has no tools and cannot act. Notes live in memory only.
@MainActor
final class ScreenObserver: ObservableObject {
    enum State: Equatable { case off, watching, paused, privateWindow }
    struct Note: Identifiable, Equatable {
        let id = UUID()
        let at: Date
        let text: String
    }

    @Published private(set) var state: State = .off { didSet { if state != oldValue { refreshLight() } } }
    @Published private(set) var notes: [Note] = []

    /// Turns screen text into one sentence with the chosen local model. Nil keeps the plain note.
    var summarize: ((String) async -> String?)?
    var isBusy: () -> Bool = { false }
    var readsChats: () -> Bool = { false }

    private let agent: MacAgentService
    private var task: Task<Void, Never>?
    private var light: NSStatusItem?
    private var lastWindow = ""
    private var lastText = ""
    private var lastSummary = Date.distantPast

    init(agent: MacAgentService) { self.agent = agent }

    var recent: [String] {
        notes.suffix(8).map { $0.at.formatted(date: .omitted, time: .shortened) + " " + $0.text }
    }

    func start() {
        guard task == nil else { return }
        state = .watching
        task = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2), tolerance: .seconds(1)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                await self.look()
            }
        }
    }

    func stop() {
        task?.cancel(); task = nil
        state = .off
        notes = []; lastWindow = ""; lastText = ""
    }

    func togglePause() {
        if state == .paused { state = .watching; lastWindow = "" } else if state != .off { state = .paused }
    }

    private func look() async {
        guard state != .paused, state != .off, let window = await agent.frontWindow(),
              window.bundleID != Bundle.main.bundleIdentifier else { return }
        let access = ObserverPolicy.access(bundleID: window.bundleID, title: window.windowTitle)
        guard access == .allowed || access == .chat && readsChats() else {
            state = .privateWindow; lastWindow = ""; return
        }
        guard state != .paused, state != .off else { return }
        state = .watching
        let key = window.bundleID + "|" + window.windowTitle
        let changedWindow = key != lastWindow
        if changedWindow {
            lastWindow = key; lastText = ""
            add(window.windowTitle.isEmpty ? "Using \(window.appName)." : "\(window.appName): \(window.windowTitle)")
        }
        // The model only runs when the text changed, and never competes with an answer.
        guard let summarize, !isBusy(), Date().timeIntervalSince(lastSummary) >= 15,
              let screen = await agent.readScreen(), screen.bundleID == window.bundleID, !screen.lines.isEmpty,
              ObserverPolicy.access(bundleID: screen.bundleID, title: screen.windowTitle) == access else { return }
        let text = screen.summary(limit: 3000)
        guard text != lastText else { return }
        lastText = text; lastSummary = .now
        if let sentence = await summarize(text), state == .watching, !Task.isCancelled { add(sentence) }
    }

    private func add(_ text: String) {
        let clean = String(text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        guard !clean.isEmpty, notes.last?.text != clean else { return }
        notes.append(.init(at: .now, text: clean))
        if notes.count > 40 { notes.removeFirst(notes.count - 40) }
    }

    /// Visible in the menu bar whenever the Observer is on, even if JARVIS is hidden.
    private func refreshLight() {
        guard state != .off else {
            if let light { NSStatusBar.system.removeStatusItem(light) }
            light = nil
            return
        }
        if light == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.target = self
            item.button?.action = #selector(lightPressed)
            light = item
        }
        let symbol: String, text: String
        switch state {
        case .paused: (symbol, text) = ("eye.slash", "JARVIS Observer is paused. Click to resume.")
        case .privateWindow: (symbol, text) = ("eye.trianglebadge.exclamationmark", "Private window: JARVIS Observer is not reading it. Click to pause.")
        default: (symbol, text) = ("eye.fill", "JARVIS Observer is watching. Click to pause.")
        }
        light?.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)
        light?.button?.toolTip = text
    }

    @objc private func lightPressed() { togglePause() }
}
