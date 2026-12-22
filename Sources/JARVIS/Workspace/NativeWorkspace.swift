import AppKit
import SwiftUI
import EventKit
import JARVISCore
import JARVISServices

@MainActor
final class WorkspaceModel: ObservableObject {
    let kind: WorkspaceKind
    @Published var rows: [WorkspaceRow] = []
    @Published var selectedID: String?
    @Published var unreadOnly = false
    @Published var loading = false
    @Published var error: String?
    @Published var search = ""
    @Published var category = "All"
    @Published var useAppleMail = false
    var visibleRows: [WorkspaceRow] {
        rows.filter { row in
            (!unreadOnly || row.unread) &&
            (category == "All" || row.category == category) &&
            (search.isEmpty || [row.title, row.subtitle, row.preview ?? row.detail].contains { $0.localizedCaseInsensitiveContains(search) })
        }
    }
    init(kind: WorkspaceKind) { self.kind = kind }
}

@MainActor
final class NativeWorkspace: NSObject, ObservableObject, NSWindowDelegate {
    private var panels: [WorkspaceKind: NSPanel] = [:]
    private var models: [WorkspaceKind: WorkspaceModel] = [:]
    private var tasks: [WorkspaceKind: Task<Void, Never>] = [:]
    private var active: WorkspaceKind?
    private let eventStore = EKEventStore()
    private let gmail = GmailConnection()
    @Published private(set) var embeddedKind: WorkspaceKind?
    @Published private(set) var embeddedExpanded = false
    var remoteVoiceURL: (() -> URL?)?
    private var calling = false
    private var lastCall: Date? {
        get { UserDefaults.standard.object(forKey: "jarvis.twilio.lastRequest") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "jarvis.twilio.lastRequest") }
    }

    func handle(_ text: String, voice: VoiceCoordinator) -> Bool {
        let current = focusedKind
        guard let intent = WorkspaceIntent.parse(text, hasPanel: current != nil) else { return false }
        voice.markProcessingComplete()
        switch intent {
        case .show(let kind):
            showEmbedded(kind)
        case .unread:
            guard current == .mail, let model = models[.mail] else { return false }
            model.unreadOnly = true; model.selectedID = nil
            UserDefaults.standard.set(true, forKey: "jarvis.workspace.unread")
        case .allMail:
            guard current == .mail, let model = models[.mail] else { return false }
            model.unreadOnly = false; model.selectedID = nil
            UserDefaults.standard.set(false, forKey: "jarvis.workspace.unread")
        case .refresh:
            if let current { refresh(current) }
        case .close:
            if let current {
                if embeddedKind == current { closeEmbedded() } else { panels[current]?.close(); clear(current) }
            }
        case .enlarge:
            if current == embeddedKind && embeddedKind != nil { embeddedExpanded.toggle() }
            else if let current, let panel = panels[current], let screen = panel.screen ?? NSScreen.main {
                let frame = screen.visibleFrame
                let size = NSSize(width: min(frame.width, panel.frame.width + 180), height: min(frame.height, panel.frame.height + 120))
                panel.setFrame(NSRect(x: frame.midX - size.width/2, y: frame.midY - size.height/2, width: size.width, height: size.height), display: true, animate: true)
            }
        case .select(let index):
            guard current == .mail, let model = models[.mail], model.visibleRows.indices.contains(index) else { return false }
            model.selectedID = model.visibleRows[index].id
        case .callOwner:
            return false // The unified chat owns the async call and its outcome.
        }
        return true
    }

    private var focusedKind: WorkspaceKind? {
        if let embeddedKind { return embeddedKind }
        if let key = NSApp.keyWindow, let match = panels.first(where: { $0.value === key && $0.value.isVisible }) { return match.key }
        if let active, panels[active]?.isVisible == true { return active }
        return WorkspaceKind.allCases.first { panels[$0]?.isVisible == true }
    }

    func showEmbedded(_ kind: WorkspaceKind) {
        if let old = embeddedKind, old != kind { closeEmbedded() }
        if models[kind] == nil {
            let model = WorkspaceModel(kind: kind)
            if kind == .mail {
                model.unreadOnly = UserDefaults.standard.bool(forKey: "jarvis.workspace.unread")
                model.useAppleMail = !gmail.connected && UserDefaults.standard.bool(forKey: "jarvis.ambient.appleMail")
            }
            models[kind] = model
        }
        embeddedKind = kind; active = kind
        refresh(kind)
    }

    func closeEmbedded() {
        guard let old = embeddedKind else { return }
        embeddedKind = nil; embeddedExpanded = false
        if panels[old]?.isVisible != true { clear(old) }
    }

    @ViewBuilder func embeddedContent() -> some View {
        if let kind = embeddedKind, let model = models[kind] {
            WorkspacePanel(gmail: gmail, model: model, refresh: { [weak self] in self?.refresh(kind) },
                           close: { [weak self] in self?.closeEmbedded() })
        }
    }

    func show(_ kind: WorkspaceKind) {
        active = kind
        if let panel = panels[kind] {
            panel.makeKeyAndOrderFront(nil)
            refresh(kind)
            return
        }
        let model = models[kind] ?? WorkspaceModel(kind: kind)
        if kind == .mail { model.unreadOnly = UserDefaults.standard.bool(forKey: "jarvis.workspace.unread") }
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: kind == .mail ? 880 : 640, height: 570),
                            styleMask: [.titled, .closable, .resizable, .utilityWindow],
                            backing: .buffered, defer: false)
        panel.delegate = self
        panel.title = kind.title
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.minSize = NSSize(width: kind == .mail ? 650 : 420, height: 400)
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.titlebarAppearsTransparent = true
        panel.contentView = NSHostingView(rootView: WorkspacePanel(gmail: gmail, model: model,
            refresh: { [weak self] in self?.refresh(kind) },
            close: { [weak self] in self?.panels[kind]?.close(); self?.clear(kind) }))
        panel.center()
        panel.setFrameAutosaveName("jarvis.workspace.\(kind.rawValue)")
        models[kind] = model
        panels[kind] = panel
        panel.makeKeyAndOrderFront(nil)
        refresh(kind)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              let kind = panels.first(where: { $0.value === window })?.key else { return }
        if embeddedKind != kind { clear(kind) }
    }

    private func clear(_ kind: WorkspaceKind) {
        tasks[kind]?.cancel()
        models[kind]?.rows = []
        models[kind]?.selectedID = nil
        models[kind]?.loading = false
        if kind == .mail { gmail.cancelConnect() }
        if active == kind { active = nil }
    }

    private func refresh(_ kind: WorkspaceKind) {
        guard let model = models[kind] else { return }
        tasks[kind]?.cancel()
        model.loading = true; model.error = nil
        if kind == .mail, !model.useAppleMail, !gmail.connected {
            model.rows = []; model.selectedID = nil; model.loading = false; return
        }
        tasks[kind] = Task { [weak self, weak model] in
            guard let self, let model else { return }
            do {
                let result: [WorkspaceRow]
                switch kind {
                case .mail:
                    if model.useAppleMail { result = try await MailWorkspaceReader.recent() }
                    else { result = try await self.gmail.recent() }
                case .calendar: result = try await self.calendarRows()
                }
                try Task.checkCancellation()
                guard self.panels[kind]?.isVisible == true || self.embeddedKind == kind else { return }
                model.rows = result
                if !result.contains(where: { $0.id == model.selectedID }) { model.selectedID = nil }
                model.loading = false
            } catch {
                guard !Task.isCancelled else { return }
                model.error = error.localizedDescription
                model.loading = false
            }
        }
    }

    func calendarRows(scope: CalendarQuery? = nil) async throws -> [WorkspaceRow] {
        let allowed: Bool = try await withCheckedThrowingContinuation { continuation in
            eventStore.requestFullAccessToEvents { granted, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: granted) }
            }
        }
        guard allowed else {
            throw WorkspaceFailure("Allow Calendar access in System Settings → Privacy & Security.")
        }
        let now = scope?.start ?? Calendar.current.startOfDay(for: Date()), end = scope?.end ?? Calendar.current.date(byAdding: .day, value: 7, to: now) ?? now.addingTimeInterval(604800)
        let predicate = eventStore.predicateForEvents(withStart: now, end: end, calendars: nil)
        return eventStore.events(matching: predicate).sorted { $0.startDate < $1.startDate }.prefix(40).map { event in
            WorkspaceRow(id: (event.eventIdentifier ?? UUID().uuidString) + String(event.startDate.timeIntervalSince1970),
                         title: event.title ?? "Untitled event",
                         subtitle: event.startDate.formatted(date: .abbreviated, time: event.isAllDay ? .omitted : .shortened),
                         detail: [event.calendar.title, event.location, event.notes].compactMap { $0 }.joined(separator: "\n"), date: event.startDate)
        }
    }

    func recentMailRows() async throws -> [WorkspaceRow] {
        if gmail.connected && models[.mail]?.useAppleMail != true { return try await gmail.recent() }
        guard models[.mail]?.useAppleMail == true || UserDefaults.standard.bool(forKey: "jarvis.ambient.appleMail") else {
            throw WorkspaceFailure("Connect Gmail in Mail, or enable Apple Mail read access in Ambient settings.")
        }
        return try await MailWorkspaceReader.recent()
    }

    func requestCall() async -> (message: String, success: Bool) {
        guard !calling, lastCall.map({ Date().timeIntervalSince($0) >= 60 }) ?? true else {
            return ("A call is already pending or was requested recently. Wait a minute before trying again.", false)
        }
        calling = true
        defer { calling = false }
        let configuration: PhoneCallConfiguration
        do {
            guard let saved = try PhoneCallStore.current() else {
                return ("Open Settings → Phone calling, save your Twilio details, then choose Check connection. The battery companion is separate.", false)
            }
            configuration = saved
        } catch { return (error.localizedDescription, false) }
        guard !Task.isCancelled else { return ("Call cancelled. Nothing was sent.", false) }
        NSApp.activate()
        let webhook = remoteVoiceURL?()
        let alert = NSAlert()
        alert.messageText = "Call your phone?"
        alert.informativeText = "Twilio will place one outbound call from \(configuration.from) to \(configuration.to). Your phone provider may charge for it. \(webhook == nil ? "This test speaks a short greeting." : "Enter your PIN after answering to talk with JARVIS.")"
        alert.addButton(withTitle: "Call")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn, !Task.isCancelled else { return ("Call cancelled. Nothing was sent.", false) }
        lastCall = .now
        do {
            try await PhoneCallService.call(configuration, webhook: webhook)
            return ("Twilio accepted the call request. This does not confirm an answer.", true)
        } catch {
            return (error.localizedDescription, false)
        }
    }

}

struct WorkspaceFailure: LocalizedError, Sendable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

private struct WorkspacePanel: View {
    @ObservedObject var gmail: GmailConnection
    @ObservedObject var model: WorkspaceModel
    let refresh: () -> Void
    let close: () -> Void

    var body: some View {
        if model.kind == .mail {
            GmailPanel(model: model, gmail: gmail, refresh: refresh, close: close)
        } else { calendarPanel }
    }

    private var calendarPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(model.kind.title, systemImage: model.kind == .mail ? "envelope" : "calendar")
                    .font(.title2.weight(.semibold))
                Spacer()
                Button("Refresh", systemImage: "arrow.clockwise", action: refresh).disabled(model.loading)
                Button("Close", systemImage: "xmark", action: close).labelStyle(.iconOnly)
            }.foregroundStyle(.cyan)
            if model.kind == .mail {
                Toggle("Unread only", isOn: $model.unreadOnly).toggleStyle(.switch)
                    .onChange(of: model.unreadOnly) { _, value in
                        model.selectedID = nil
                        UserDefaults.standard.set(value, forKey: "jarvis.workspace.unread")
                    }
            }
            if model.loading { ProgressView("Loading…") }
            if let error = model.error { Text(error).foregroundStyle(.orange).textSelection(.enabled) }
            if model.visibleRows.isEmpty && !model.loading && model.error == nil {
                ContentUnavailableView("Nothing to show", systemImage: model.kind == .mail ? "tray" : "calendar")
            } else {
                HSplitView {
                    List(selection: $model.selectedID) {
                        ForEach(model.visibleRows) { row in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    if row.unread { Circle().fill(.cyan).frame(width: 6, height: 6) }
                                    Text(row.title).font(.headline).lineLimit(2)
                                }
                                Text(row.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }.padding(.vertical, 5).tag(row.id)
                        }
                    }.frame(minWidth: 180)
                    ScrollView {
                        if let row = model.visibleRows.first(where: { $0.id == model.selectedID }) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(row.title).font(.title3.weight(.semibold))
                                Text(row.subtitle).foregroundStyle(.secondary)
                                Divider()
                                Text(row.detail).textSelection(.enabled)
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
                        } else { Text("Select an item").foregroundStyle(.secondary).padding() }
                    }.frame(minWidth: 150)
                }
            }
        }
        .padding(20)
        .background(DesktopGlass()).jarvisGlass(cornerRadius: 20, tint: .cyan.opacity(0.20), glowIntensity: 0.6)
        .preferredColorScheme(.dark)
    }
}
