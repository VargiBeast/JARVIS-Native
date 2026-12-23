import SwiftUI
import UIKit
import Network
import BackgroundTasks

@main
struct JARVISPhoneApp: App {
    @StateObject private var link = PhoneLink()
    @Environment(\.scenePhase) private var scene
    var body: some Scene {
        WindowGroup {
            PhoneScreen(link: link)
                .preferredColorScheme(.dark)
                .onChange(of: scene) { _, state in
                    if state == .active { link.enterForeground() }
                    else if state == .background { link.enterBackground() }
                }
                .onAppear { if scene == .active { link.enterForeground() } }
        }
        .backgroundTask(.appRefresh(PhoneLink.refreshIdentifier)) { [link] in
            await link.backgroundRefresh()
        }
    }
}
@MainActor
final class PhoneLink: ObservableObject {
    static let refreshIdentifier = (Bundle.main.bundleIdentifier ?? "com.jarvis.native.phone") + ".battery.refresh"
    @Published var secret = DevicePairing.loadSecret(account: "phone") ?? ""
    @Published private(set) var status = "Not paired"
    @Published private(set) var percent: Int?
    @Published private(set) var hosts: [NWEndpoint] = []
    @Published var selectedHost: NWEndpoint? {
        didSet { if oldValue != selectedHost, selectedHost != nil { nextAttempt = .distantPast; sendBattery() } }
    }
    @Published private(set) var lastConfirmed: Date? = UserDefaults.standard.object(forKey: "jarvis.phone.lastConfirmed") as? Date
    @Published var remoteText = ""
    @Published private(set) var remoteReply = ""
    @Published var backgroundSharing = UserDefaults.standard.object(forKey: "jarvis.phone.background") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(backgroundSharing, forKey: "jarvis.phone.background")
            if backgroundSharing { scheduleRefresh() }
            else { refreshRequestedThisLaunch = false; BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshIdentifier); transitionTask?.cancel() }
        }
    }
    @Published private(set) var backgroundStatus = "iOS decides when background refresh is allowed."
    private var browserRevision = UUID()
    private var browser: NWBrowser?
    private var observers: [NSObjectProtocol] = []
    private var heartbeat: Task<Void, Never>?
    private var transitionTask: Task<Void, Never>?
    private var connection: NWConnection?
    private var remoteBrowser: NWBrowser?
    private var remoteTimeout: Task<Void, Never>?
    private var remoteToken = UUID()
    private var deadline: Task<Void, Never>?
    private var retry = BatteryRetry()
    private var nextAttempt = Date.distantPast
    private var lastAttempt = Date.distantPast
    private var nextDiscovery = Date.distantPast
    private var foreground = false
    private var refreshRequestedThisLaunch = false
    private var backgroundWork = false
    private var shortTask = UIBackgroundTaskIdentifier.invalid
    private let deviceID: UUID = {
        if let raw = UserDefaults.standard.string(forKey: "jarvis.device.id"), let id = UUID(uuidString: raw) { return id }
        let id = UUID(); UserDefaults.standard.set(id.uuidString, forKey: "jarvis.device.id"); return id
    }()
    private var paired: Bool { DevicePairing.loadSecret(account: "phone") != nil }

    func pair() {
        do {
            try DevicePairing.saveSecret(secret.trimmingCharacters(in: .whitespacesAndNewlines), account: "phone")
            secret = DevicePairing.loadSecret(account: "phone") ?? ""
            lastConfirmed = nil
            UserDefaults.standard.removeObject(forKey: "jarvis.phone.lastConfirmed")
            UserDefaults.standard.removeObject(forKey: "jarvis.phone.host")
            stopDiscovery(); retry.succeeded(); nextAttempt = .distantPast
            enterForeground()
        } catch { status = error.localizedDescription }
    }
    func revoke() {
        transitionTask?.cancel(); stopDiscovery()
        heartbeat?.cancel(); heartbeat = nil
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshIdentifier)
        refreshRequestedThisLaunch = false
        DevicePairing.deleteSecret(account: "phone")
        UserDefaults.standard.removeObject(forKey: "jarvis.phone.host")
        UserDefaults.standard.removeObject(forKey: "jarvis.phone.lastConfirmed")
        secret = ""; lastConfirmed = nil; status = "Not paired"
    }

    func enterForeground() {
        foreground = true; transitionTask?.cancel(); endShortTask()
        scheduleRefresh()
        guard paired else { status = "Enter your Mac pairing key"; return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        startDiscovery()
        if observers.isEmpty {
            for name in [UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor in self?.sendBattery() }
                })
            }
        }
        guard heartbeat == nil else { return }
        heartbeat = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.foreground, self.paired else { return }
                self.tick()
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
            }
        }
    }
    func enterBackground() {
        foreground = false
        heartbeat?.cancel(); heartbeat = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }; observers.removeAll()
        scheduleRefresh()
        guard paired, backgroundSharing, !backgroundWork else { if !backgroundWork { stopDiscovery() }; return }
        // If iOS grants finishing time, make one bounded attempt before suspension.
        guard shortTask == .invalid else { return }
        shortTask = UIApplication.shared.beginBackgroundTask(withName: "JARVIS battery report") { [weak self] in
            Task { @MainActor in self?.transitionTask?.cancel(); self?.endShortTask() }
        }
        guard shortTask != .invalid else { stopDiscovery(); return }
        transitionTask = Task { [weak self] in
            guard let self else { return }
            await self.syncOnce()
            self.endShortTask()
        }
    }
    private func endShortTask() {
        if shortTask != .invalid { UIApplication.shared.endBackgroundTask(shortTask); shortTask = .invalid }
    }
    private func scheduleRefresh() {
        guard paired, backgroundSharing, !refreshRequestedThisLaunch else { return }
        guard UIApplication.shared.backgroundRefreshStatus == .available else {
            backgroundStatus = "Background App Refresh is disabled or restricted. Updates still work while active."
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshIdentifier)
        request.earliestBeginDate = Date().addingTimeInterval(15 * 60)
        do {
            // Submitting the same identifier replaces its pending request.
            try BGTaskScheduler.shared.submit(request)
            refreshRequestedThisLaunch = true
            backgroundStatus = "Background refresh requested; iOS chooses the actual time."
        } catch { backgroundStatus = "Could not schedule background refresh. Active updates still work." }
    }
    func backgroundRefresh() async {
        refreshRequestedThisLaunch = false
        scheduleRefresh()
        guard paired, backgroundSharing, !foreground else { return }
        await syncOnce()
    }
    private func syncOnce() async {
        guard !backgroundWork, paired, !foreground, backgroundSharing else { return }
        backgroundWork = true
        let previous = lastConfirmed
        UIDevice.current.isBatteryMonitoringEnabled = true
        defer {
            backgroundWork = false
            if !foreground { stopDiscovery() }
        }
        nextAttempt = .distantPast; startDiscovery()
        for _ in 0..<14 {
            guard !Task.isCancelled, !foreground, paired, backgroundSharing else { return }
            tick()
            if lastConfirmed != previous { return }
            do { try await Task.sleep(for: .seconds(1)) } catch { return }
        }
    }
    private func tick() {
        if browser == nil, Date() >= nextDiscovery { startDiscovery() }
        if Date() >= nextAttempt { sendBattery(force: false) }
    }
    private static func hostKey(_ endpoint: NWEndpoint) -> String? {
        if case let .service(name, type, domain, _) = endpoint { return [name,type,domain].joined(separator: "|") }
        return nil
    }
    private func startDiscovery() {
        guard browser == nil, paired, foreground || backgroundWork else { return }
        let parameters = NWParameters.tcp; parameters.requiredInterfaceType = .wifi
        let token = browserRevision
        let next = NWBrowser(for: .bonjour(type: "_jarvis-bat._tcp", domain: "local."), using: parameters)
        next.browseResultsChangedHandler = { [weak self] results, _ in
            let endpoints = results.map(\.endpoint)
            Task { @MainActor in
                guard let self, self.browserRevision == token, self.browser != nil else { return }
                self.hosts = endpoints
                if let selected = self.selectedHost, !endpoints.contains(selected) {
                    self.selectedHost = nil
                    self.connection?.cancel(); self.connection = nil
                }
                let saved = UserDefaults.standard.string(forKey: "jarvis.phone.host")
                if let saved, let match = endpoints.first(where: { Self.hostKey($0) == saved }) {
                    self.selectedHost = match
                } else if saved == nil && endpoints.count == 1 { self.selectedHost = endpoints.first }
                if endpoints.isEmpty { self.status = "Waiting for Mac on local Wi-Fi" }
                else if self.selectedHost == nil { self.status = "Select your paired Mac" }
                self.tickSend()
            }
        }
        next.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self, self.browserRevision == token else { return }
                switch state {
                case .failed:
                    self.stopDiscovery(); self.nextDiscovery = .now.addingTimeInterval(10)
                    self.status = "Local discovery failed · retrying when available"
                case .waiting: self.status = "Waiting for local Wi-Fi or Local Network permission"
                default: break
                }
            }
        }
        browser = next; status = "Finding your Mac"
        UIDevice.current.isBatteryMonitoringEnabled = true
        next.start(queue: .global(qos: .utility))
    }
    private func tickSend() { if Date() >= nextAttempt { sendBattery(force: false) } }
    private func stopDiscovery() {
        browserRevision = UUID(); browser?.cancel(); browser = nil
        deadline?.cancel(); deadline = nil; connection?.cancel(); connection = nil
        hosts = []; selectedHost = nil
        UIDevice.current.isBatteryMonitoringEnabled = false
        if paired && !foreground && !backgroundWork { status = "Background updates depend on iOS scheduling" }
    }
    func sendRemoteRequest() {
        let transcript = remoteText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard paired, !transcript.isEmpty, let key = DevicePairing.loadSecret(account: "phone") else { return }
        remoteReply = "Sending to the Mac…"
        let token = UUID()
        remoteToken = token
        remoteTimeout?.cancel()
        remoteTimeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(95)) } catch { return }
            guard let self, self.remoteToken == token else { return }
            self.remoteBrowser?.cancel()
            self.remoteReply = "No answer from the Mac. Check that JARVIS is running there, Everywhere is on, and both devices share a network."
        }
        let parameters = NWParameters.tcp
        remoteBrowser?.cancel()
        let browser = NWBrowser(for: .bonjour(type: EverywhereProtocol.bonjourType, domain: "local."), using: parameters)
        remoteBrowser = browser
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let endpoint = results.first?.endpoint else { return }
            browser.cancel()
            let connection = NWConnection(to: endpoint, using: parameters)
            connection.start(queue: .global(qos: .utility))
            connection.receive(minimumIncompleteLength: 32, maximumLength: 32) { challenge, _, _, error in
                guard error == nil, let challenge, challenge.count == 32,
                      let request = try? EverywhereProtocol.sealRequest(.init(deviceID: UUID(), transcript: transcript), challenge: challenge, secret: key) else {
                    Task { @MainActor in self?.finishRemote(token, "The Mac did not accept the voice request.") }
                    connection.cancel(); return
                }
                let length = UInt32(request.count)
                let prefix = Data([UInt8((length >> 24) & 255), UInt8((length >> 16) & 255), UInt8((length >> 8) & 255), UInt8(length & 255)])
                connection.send(content: prefix + request, completion: .contentProcessed { error in
                    guard error == nil else { connection.cancel(); return }
                    connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { header, _, _, error in
                        guard error == nil, let header, header.count == 4 else { connection.cancel(); return }
                        let size = header.reduce(0) { ($0 << 8) | Int($1) }
                        guard (28...12_000).contains(size) else { connection.cancel(); return }
                        connection.receive(minimumIncompleteLength: size, maximumLength: size) { payload, _, _, error in
                            let reply = payload.flatMap { try? EverywhereProtocol.openReply($0, challenge: challenge, secret: key) }
                            Task { @MainActor in self?.finishRemote(token, reply?.text ?? "No authenticated reply from the Mac.") }
                            connection.cancel()
                        }
                    }
                })
            }
        }
        browser.start(queue: .global(qos: .utility))
    }

    private func finishRemote(_ token: UUID, _ text: String) {
        guard remoteToken == token else { return }
        remoteTimeout?.cancel()
        remoteReply = text
    }

    func sendBattery(force: Bool = true) {
        guard paired, foreground || backgroundWork, browser != nil, connection == nil,
              force || Date() >= nextAttempt, Date().timeIntervalSince(lastAttempt) >= 2,
              let endpoint = selectedHost, hosts.contains(endpoint), let key = DevicePairing.loadSecret(account: "phone") else { return }
        let battery = UIDevice.current.batteryLevel, state = UIDevice.current.batteryState
        guard battery >= 0, state != .unknown else { status = "Waiting for battery sensor"; return }
        let p = Int((battery * 100).rounded()); percent = p
        let report = PhoneBatterySnapshot(deviceID: deviceID, deviceName: UIDevice.current.name, percent: p, charging: state == .charging || state == .full)
        lastAttempt = .now
        let parameters = NWParameters.tcp; parameters.requiredInterfaceType = .wifi
        let conn = NWConnection(to: endpoint, using: parameters); connection = conn
        conn.start(queue: .global(qos: .utility))
        conn.receive(minimumIncompleteLength: 32, maximumLength: 32) { [weak self] bytes, _, _, error in
            guard error == nil, let bytes, bytes.count == 32, let payload = try? DevicePairing.seal(report, challenge: bytes, secret: key) else {
                Task { @MainActor in self?.finished(conn, endpoint: endpoint, confirmed: false) }; return
            }
            let length = UInt32(payload.count)
            let prefix = Data([UInt8((length >> 24) & 255), UInt8((length >> 16) & 255), UInt8((length >> 8) & 255), UInt8(length & 255)])
            conn.send(content: prefix + payload, completion: .contentProcessed { [weak self] error in
                guard error == nil else { Task { @MainActor in self?.finished(conn, endpoint: endpoint, confirmed: false) }; return }
                conn.receive(minimumIncompleteLength: 30, maximumLength: 30) { [weak self] ack, _, _, error in
                    let valid = error == nil && (ack.map { DevicePairing.verifyAcknowledgement($0, challenge: bytes, secret: key) } ?? false)
                    Task { @MainActor in self?.finished(conn, endpoint: endpoint, confirmed: valid) }
                }
            })
        }
        deadline = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(7)) } catch { return }
            self?.finished(conn, endpoint: endpoint, confirmed: false)
        }
    }
    private func finished(_ conn: NWConnection, endpoint: NWEndpoint, confirmed: Bool) {
        guard connection === conn else { conn.cancel(); return }
        conn.cancel(); connection = nil; deadline?.cancel(); deadline = nil
        if confirmed {
            retry.succeeded(); lastConfirmed = .now
            UserDefaults.standard.set(lastConfirmed, forKey: "jarvis.phone.lastConfirmed")
            if let key = Self.hostKey(endpoint) { UserDefaults.standard.set(key, forKey: "jarvis.phone.host") }
            status = "Paired · battery confirmed by Mac"
        } else {
            retry.failed(); status = "Mac did not confirm report · retrying safely"
        }
        nextAttempt = .now.addingTimeInterval(retry.delay)
    }
}

struct PhoneScreen: View {
    @ObservedObject var link: PhoneLink
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack { Image(systemName: "waveform.circle").font(.system(size: 32)); Text("J.A.R.V.I.S.").font(.title2.weight(.semibold)) }.foregroundStyle(.cyan)
                Text("Connected devices").font(.largeTitle.weight(.semibold))
                VStack(alignment: .leading, spacing: 14) {
                    Label("iPhone battery", systemImage: "battery.100percent").font(.headline)
                    Text(link.percent.map { "\($0)%" } ?? "—").font(.system(size: 56, weight: .light)).monospacedDigit()
                    if let percent = link.percent { ProgressView(value: Double(percent), total: 100).tint(.green) }
                    Text(link.status).font(.caption).foregroundStyle(.secondary)
                    if let date = link.lastConfirmed { Text("Last confirmed: " + date.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(.secondary) }
                }.padding(22).frame(maxWidth: .infinity, alignment: .leading).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 25))
                VStack(alignment: .leading, spacing: 15) {
                    Text("Secure pairing").font(.headline)
                    SecureField("Pairing key displayed on your Mac", text: $link.secret).textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                    Button("Save pairing key") { link.pair() }.buttonStyle(.borderedProminent).tint(.cyan)
                    Toggle("Automatic background refresh", isOn: $link.backgroundSharing)
                        Text(link.backgroundStatus).font(.caption).foregroundStyle(.secondary)
                    if !link.hosts.isEmpty {
                        Picker("Mac", selection: $link.selectedHost) {
                            Text("Select your Mac").tag(nil as NWEndpoint?)
                            ForEach(link.hosts, id: \.self) { host in Text(String(describing: host)).tag(Optional(host)) }
                        }
                        Button("Send battery now") { link.sendBattery() }
                    }
                    Button("Remove pairing", role: .destructive) { link.revoke() }
                    Text("Open Settings on your Mac, enable battery sharing, reveal and copy the one-device enrollment key. Paste it here, save, and select your Mac. Reports are automatic while active and opportunistically when iOS grants background time. A suspended or force-quit app cannot guarantee updates. No email, contacts or location are collected.").font(.footnote).foregroundStyle(.secondary)
                    Text("JARVIS Everywhere").font(.headline)
                    TextField("Ask the Mac from this iPhone", text: $link.remoteText, axis: .vertical)
                    Button("Send to Mac") { link.sendRemoteRequest() }.buttonStyle(.borderedProminent).tint(.cyan)
                    if !link.remoteReply.isEmpty { Text(link.remoteReply).font(.callout) }
                    Text("Uses the same pairing key. AirPods and Apple Watch speech stay on the iPhone; this app sends the transcript to the Mac. Remote networks need a user-provided path such as Tailscale. See the Mac docs.").font(.footnote).foregroundStyle(.secondary)
                }.padding(22).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 25))
            }.padding(24)
        }.background(LinearGradient(colors: [.black, Color(red: 0.02, green: 0.12, blue: 0.20)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }
}
