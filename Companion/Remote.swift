import LocalAuthentication
import Network
import SwiftUI
import UIKit
import UserNotifications
import WatchConnectivity

/// Talks to the Mac: directly on the home network, or through a private network such as Tailscale.
@MainActor
final class MissionRemote: ObservableObject {
    @Published private(set) var state = RemoteState()
    @Published private(set) var status = "Connecting to your Mac…"
    @Published private(set) var reachable = false
    @Published private(set) var busy = false
    @Published private(set) var answer = ""
    @Published var awayHost = UserDefaults.standard.string(forKey: "jarvis.phone.away") ?? "" {
        didSet { UserDefaults.standard.set(awayHost, forKey: "jarvis.phone.away") }
    }
    @Published var notifies = UserDefaults.standard.bool(forKey: "jarvis.phone.notify") {
        didSet {
            UserDefaults.standard.set(notifies, forKey: "jarvis.phone.notify")
            if notifies && !oldValue { askToNotify() }
        }
    }
    private var loop: Task<Void, Never>?
    private var usedAway = false
    private var watch: WatchBridge?

    // MARK: Staying up to date

    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if !self.busy { await self.refresh() }
                do { try await Task.sleep(for: .seconds(self.reachable ? 4 : 10)) } catch { return }
            }
        }
    }
    func pause() { loop?.cancel(); loop = nil }

    func refresh() async {
        guard DevicePairing.loadSecret(account: "phone") != nil else { reachable = false; status = "Pair this iPhone with your Mac first."; return }
        do { apply(try await send(RemoteRequest(deviceID: PhoneLink.deviceID, action: .status), patience: 12)) }
        catch { reachable = false; status = problem(error) }
    }
    func checkInBackground() async {
        guard notifies, DevicePairing.loadSecret(account: "phone") != nil else { return }
        if let next = try? await send(RemoteRequest(deviceID: PhoneLink.deviceID, action: .status), patience: 10) { apply(next) }
    }

    private func apply(_ next: RemoteState) {
        state = next; reachable = true
        status = next.stopped ? "The emergency stop is on." : usedAway ? "Connected away from home" : "Connected at home"
        notifyIfNeeded(next.items)
    }
    private func problem(_ error: Error) -> String {
        awayHost.isEmpty ? "Your Mac was not found on this network. Check that JARVIS is open and Everywhere is on. To connect away from home, set up Tailscale under Mac."
            : "Your Mac was not found here or at \(awayHost). Check that JARVIS is open, Everywhere is on and Tailscale is connected on both."
    }

    // MARK: Actions

    func perform(_ action: RemoteRequest.Action, _ item: RemoteItem? = nil, text: String = "") async {
        guard !busy else { return }
        if action == .approve, !(await confirmed(item?.step ?? "this step")) { return }
        busy = true; answer = action == .ask ? "Working on it…" : ""
        defer { busy = false }
        do {
            let next = try await send(RemoteRequest(deviceID: PhoneLink.deviceID, action: action, text: text, target: item?.id, token: item?.token), patience: action == .ask ? 95 : 15)
            apply(next); answer = next.text
        } catch { reachable = false; answer = problem(error) }
    }

    /// Face ID, Touch ID or the passcode before every yes.
    private func confirmed(_ step: String) async -> Bool {
        let context = LAContext()
        do { return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Allow JARVIS to: " + String(step.prefix(120))) }
        catch { answer = "Not approved."; return false }
    }

    // MARK: Connection

    func send(_ request: RemoteRequest, patience: Double) async throws -> RemoteState {
        guard let secret = DevicePairing.loadSecret(account: "phone") else { throw PairingError.storage }
        let host = awayHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let away: NWEndpoint? = host.isEmpty ? nil : NWEndpoint.Port(rawValue: RemoteWire.port).map { .hostPort(host: .init(host), port: $0) }
        // Whatever worked last is tried first.
        if usedAway, let away, let state = try? await talk(to: away, request, secret: secret, patience: patience) { return state }
        if let near = await Self.nearby() {
            let state = try await talk(to: near, request, secret: secret, patience: patience)
            usedAway = false
            return state
        }
        guard !usedAway, let away else { usedAway = false; throw PairingError.closed }
        let state = try await talk(to: away, request, secret: secret, patience: patience)
        usedAway = true
        return state
    }

    private func talk(to endpoint: NWEndpoint, _ request: RemoteRequest, secret: String, patience: Double) async throws -> RemoteState {
        let connection = NWConnection(to: endpoint, using: .tcp)
        connection.start(queue: .global(qos: .userInitiated))
        defer { connection.cancel() }
        let greeting = Task { try await Task.sleep(for: .seconds(5)); connection.cancel() }
        defer { greeting.cancel() }
        let challenge = try await RemoteWire.read(connection, count: 32)
        greeting.cancel()
        let limit = Task { try await Task.sleep(for: .seconds(patience)); connection.cancel() }
        defer { limit.cancel() }
        try await RemoteWire.write(RemoteWire.frame(RemoteCrypto.sealRequest(request, challenge: challenge, secret: secret)), to: connection)
        let reply = try await RemoteWire.readFrame(connection, limit: RemoteWire.replyLimit)
        return try RemoteCrypto.openState(reply, challenge: challenge, secret: secret)
    }

    private static func nearby() async -> NWEndpoint? {
        let browser = NWBrowser(for: .bonjour(type: EverywhereProtocol.bonjourType, domain: "local."), using: .tcp)
        let results = AsyncStream<NWEndpoint?> { continuation in
            browser.browseResultsChangedHandler = { found, _ in
                if let endpoint = found.first?.endpoint { continuation.yield(endpoint); continuation.finish() }
            }
            browser.stateUpdateHandler = { state in
                if case .failed = state { continuation.finish() }
            }
        }
        browser.start(queue: .global(qos: .userInitiated))
        let limit = Task { try await Task.sleep(for: .milliseconds(2500)); browser.cancel() }
        defer { limit.cancel(); browser.cancel() }
        return await withTaskGroup(of: NWEndpoint?.self) { group in
            group.addTask { for await endpoint in results { return endpoint }; return nil }
            group.addTask { try? await Task.sleep(for: .milliseconds(2600)); return nil }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
    }

    // MARK: Notifications

    private func askToNotify() {
        Task {
            let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
            if !allowed { notifies = false; status = "Allow notifications for JARVIS in the Settings app first." }
        }
    }
    private func notifyIfNeeded(_ items: [RemoteItem]) {
        let waiting = items.filter(\.needsUser), key = "jarvis.phone.notified"
        let known = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])
        let marks = waiting.map { $0.token ?? $0.id.uuidString + $0.detail }
        UserDefaults.standard.set(marks, forKey: key)
        guard notifies, UIApplication.shared.applicationState != .active else { return }
        for (item, mark) in zip(waiting, marks) where !known.contains(mark) {
            let content = UNMutableNotificationContent()
            content.title = item.status == "asking" ? "JARVIS has a question" : "JARVIS needs your yes"
            // Details stay off the lock screen.
            content.body = "Open JARVIS to see it."
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: item.id.uuidString, content: content, trigger: nil))
        }
    }

    // MARK: Apple Watch

    func connectWatch() {
        guard watch == nil, WCSession.isSupported() else { return }
        watch = WatchBridge { [weak self] request in
            guard let self else { return nil }
            // The iPhone holds the key. The Watch only says what the user pressed.
            var own = request
            own.deviceID = PhoneLink.deviceID; own.sentAt = .now
            guard let next = try? await self.send(own, patience: request.action == .ask ? 60 : 15) else { return nil }
            self.apply(next)
            return next
        }
    }
}

private struct ReplyBox: @unchecked Sendable { let reply: (Data) -> Void }

private final class WatchBridge: NSObject, WCSessionDelegate, @unchecked Sendable {
    private let handle: @MainActor @Sendable (RemoteRequest) async -> RemoteState?
    init(_ handle: @escaping @MainActor @Sendable (RemoteRequest) async -> RemoteState?) {
        self.handle = handle
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }
    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    func session(_ session: WCSession, didReceiveMessageData data: Data, replyHandler: @escaping (Data) -> Void) {
        let box = ReplyBox(reply: replyHandler), handle = handle
        guard let request = try? JSONDecoder().decode(RemoteRequest.self, from: data) else { replyHandler(Data()); return }
        Task { @MainActor in
            let state = await handle(request)
            box.reply(state.flatMap { try? JSONEncoder().encode($0) } ?? Data())
        }
    }
}

struct PhoneTabs: View {
    @ObservedObject var link: PhoneLink
    @ObservedObject var remote: MissionRemote
    @State private var tab = 0
    var body: some View {
        TabView(selection: $tab) {
            MissionsScreen(remote: remote).tabItem { Label("Missions", systemImage: "scope") }.tag(0)
                .badge(remote.state.items.filter(\.needsUser).count)
            AskScreen(remote: remote).tabItem { Label("Ask", systemImage: "waveform") }.tag(1)
            PhoneScreen(link: link, remote: remote).tabItem { Label("Mac", systemImage: "desktopcomputer") }.tag(2)
        }
        .tint(.orange)
        .onAppear { if !link.paired { tab = 2 } }
    }
}

private struct MissionsScreen: View {
    @ObservedObject var remote: MissionRemote
    var body: some View {
        NavigationStack {
            List {
                if !remote.reachable || remote.state.stopped { Text(remote.status).foregroundStyle(.secondary) }
                if !remote.answer.isEmpty { Text(remote.answer) }
                if remote.reachable && remote.state.items.isEmpty {
                    Text("No missions. Give JARVIS a goal under Ask, such as “find three flights to London and compare them”.").foregroundStyle(.secondary)
                }
                ForEach(remote.state.items) { item in Section { RemoteItemRow(item: item, remote: remote) } }
            }
            .navigationTitle("Missions")
            .refreshable { await remote.refresh() }
            .toolbar {
                Button("Stop everything", systemImage: "stop.circle.fill", role: .destructive) { Task { await remote.perform(.stopAll) } }
                    .labelStyle(.titleAndIcon).tint(.red).disabled(remote.busy)
            }
        }
    }
}

private struct RemoteItemRow: View {
    let item: RemoteItem
    @ObservedObject var remote: MissionRemote
    @State private var reply = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.title).font(.headline)
            Text(item.label).font(.subheadline).foregroundStyle(item.needsUser ? Color.orange : .secondary)
            if let step = item.step { Text(step) }
            if !item.detail.isEmpty { Text(item.detail).font(.callout).foregroundStyle(.secondary).textSelection(.enabled) }
            if item.status == "asking" {
                TextField("Your answer", text: $reply, axis: .vertical).textFieldStyle(.roundedBorder)
                Button("Send answer") { let words = reply; reply = ""; Task { await remote.perform(.answer, item, text: words) } }
                    .buttonStyle(.borderedProminent).disabled(reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            HStack {
                if item.status == "proposed" { Button("Start") { Task { await remote.perform(.start, item) } }.buttonStyle(.borderedProminent) }
                if item.token != nil {
                    if remote.state.canApprove {
                        Button("Allow", systemImage: "faceid") { Task { await remote.perform(.approve, item) } }.buttonStyle(.borderedProminent)
                    }
                    Button("Don't allow") { Task { await remote.perform(.deny, item) } }.buttonStyle(.bordered)
                } else if item.isOpen {
                    Button("Stop", role: .destructive) { Task { await remote.perform(.stop, item) } }.buttonStyle(.bordered)
                }
            }
            if item.token != nil && !remote.state.canApprove {
                Text("To allow steps from here, turn it on in Settings → Devices on your Mac.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.borderless)
        .disabled(remote.busy)
        .padding(.vertical, 4)
    }
}

private struct AskScreen: View {
    @ObservedObject var remote: MissionRemote
    @State private var words = ""
    @FocusState private var focused: Bool
    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                ScrollView {
                    Text(remote.answer.isEmpty ? "Ask a question or give JARVIS a goal. The Mac does the work." : remote.answer)
                        .foregroundStyle(remote.answer.isEmpty ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                }
                if remote.busy { ProgressView() }
                HStack(alignment: .bottom) {
                    TextField("Ask your Mac", text: $words, axis: .vertical).lineLimit(1...5).textFieldStyle(.roundedBorder).focused($focused)
                    Button("Send", systemImage: "arrow.up.circle.fill") {
                        let text = words
                        words = ""; focused = false
                        Task { await remote.perform(.ask, text: text) }
                    }
                    .labelStyle(.iconOnly).font(.title).disabled(remote.busy || words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
            .navigationTitle("Ask")
        }
    }
}

struct AwaySettings: View {
    @ObservedObject var remote: MissionRemote
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Away from home").font(.headline)
            Text(remote.status).font(.caption).foregroundStyle(.secondary)
            TextField("Your Mac's Tailscale name or address", text: $remote.awayHost)
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL).textFieldStyle(.roundedBorder)
            Text("Install Tailscale on the Mac and this iPhone and sign in to the same account. Then enter the Mac's name from the Tailscale app. Leave this empty to use JARVIS at home only.").font(.footnote).foregroundStyle(.secondary)
            Toggle("Tell me when a mission needs me", isOn: $remote.notifies)
            Text("Without a server, iOS decides how often JARVIS may check in the background. It can take a while.").font(.footnote).foregroundStyle(.secondary)
        }.padding(22).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 25))
    }
}
