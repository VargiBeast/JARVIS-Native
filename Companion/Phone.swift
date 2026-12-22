import SwiftUI
import UIKit
import Network

@main
struct JARVISPhoneApp: App {
    @StateObject private var link = PhoneLink()
    @Environment(\.scenePhase) private var scene
    var body: some Scene {
        WindowGroup {
            PhoneScreen(link: link)
                .preferredColorScheme(.dark)
                .onChange(of: scene) { _, state in if state == .active { link.start() } else { link.stop() } }
                .onAppear { link.start() }
        }
    }
}
@MainActor
final class PhoneLink: ObservableObject {
    @Published var secret = DevicePairing.loadSecret(account: "phone") ?? ""
    @Published private(set) var status = "Not paired"
    @Published private(set) var percent: Int?
    @Published private(set) var hosts: [NWEndpoint] = []
    @Published var selectedHost: NWEndpoint? {
        didSet { if oldValue != selectedHost, selectedHost != nil { sendBattery() } }
    }
    @Published private(set) var lastConfirmed: Date?
    private var browserRevision = UUID()
    private var observers: [NSObjectProtocol] = []
    private var browser: NWBrowser?
    private var task: Task<Void, Never>?
    private var connection: NWConnection?
    private let deviceID: UUID = {
        if let raw = UserDefaults.standard.string(forKey: "jarvis.device.id"), let id = UUID(uuidString: raw) { return id }
        let id = UUID(); UserDefaults.standard.set(id.uuidString, forKey: "jarvis.device.id"); return id
    }()
    func pair() {
        lastConfirmed = nil
        do { try DevicePairing.saveSecret(secret.trimmingCharacters(in: .whitespacesAndNewlines), account: "phone"); secret = DevicePairing.loadSecret(account: "phone") ?? ""; start() }
        catch { status = error.localizedDescription }
    }
    func revoke() { stop(); DevicePairing.deleteSecret(account: "phone"); secret = ""; lastConfirmed = nil; status = "Not paired" }
    func start() {
        stop()
        guard DevicePairing.loadSecret(account: "phone") != nil else { status = "Enter your Mac pairing key"; return }
        UIDevice.current.isBatteryMonitoringEnabled = true
        let params = NWParameters.tcp; params.requiredInterfaceType = .wifi
        let token = browserRevision
        let browser = NWBrowser(for: .bonjour(type: "_jarvis-bat._tcp", domain: nil), using: params)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let endpoints = results.map(\.endpoint)
            Task { @MainActor in
                guard let self, self.browserRevision == token, self.browser != nil else { return }
                self.hosts = endpoints
                if let selected = self.selectedHost, !endpoints.contains(selected) { self.selectedHost = nil }
                if endpoints.count == 1 { self.selectedHost = endpoints.first }
            }
        }
        browser.stateUpdateHandler = { [weak self] state in
            Task { @MainActor in
                guard let self, self.browserRevision == token else { return }
                switch state {
                case .failed(let error): self.status = "Discovery failed: " + error.localizedDescription
                case .waiting(let error): self.status = "Waiting for local network: " + error.localizedDescription
                default: break
                }
            }
        }
        self.browser = browser; browser.start(queue: .global(qos: .utility)); status = "Finding your Mac"
        for name in [UIDevice.batteryLevelDidChangeNotification, UIDevice.batteryStateDidChangeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.sendBattery() }
            })
        }
        task = Task { [weak self] in
            while !Task.isCancelled {
                self?.sendBattery()
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }
    func stop() {
        browserRevision = UUID(); task?.cancel(); task = nil; browser?.cancel(); browser = nil
        connection?.cancel(); connection = nil; hosts = []
        observers.forEach { NotificationCenter.default.removeObserver($0) }; observers.removeAll()
        UIDevice.current.isBatteryMonitoringEnabled = false
        if DevicePairing.loadSecret(account: "phone") != nil { status = "Paused · open companion to update" }
    }
    func sendBattery() {
        guard browser != nil, let endpoint = selectedHost, hosts.contains(endpoint), let key = DevicePairing.loadSecret(account: "phone") else { return }
        let battery = UIDevice.current.batteryLevel
        guard battery >= 0 else { status = "Battery unavailable on this device"; return }
        let p = Int((battery * 100).rounded()); percent = p
        let state = UIDevice.current.batteryState
        guard state != .unknown else { status = "Waiting for battery charging status"; return }
        let report = PhoneBatterySnapshot(deviceID: deviceID, deviceName: UIDevice.current.name, percent: p, charging: state == .charging || state == .full)
        connection?.cancel()
        let params = NWParameters.tcp; params.requiredInterfaceType = .wifi
        let conn = NWConnection(to: endpoint, using: params); connection = conn
        conn.start(queue: .global(qos: .utility))
        conn.receive(minimumIncompleteLength: 32, maximumLength: 32) { [weak self] bytes, _, _, error in
            guard error == nil, let bytes, let payload = try? DevicePairing.seal(report, challenge: bytes, secret: key) else {
                conn.cancel(); Task { @MainActor in if self?.connection === conn { self?.status = "Connection failed" } }; return
            }
            let length = UInt32(payload.count)
            let prefix = Data([UInt8((length >> 24) & 255), UInt8((length >> 16) & 255), UInt8((length >> 8) & 255), UInt8(length & 255)])
            conn.send(content: prefix + payload, completion: .contentProcessed { [weak self] error in
                guard error == nil else {
                    conn.cancel(); Task { @MainActor in self?.status = "Could not send report" }; return
                }
                conn.receive(minimumIncompleteLength: 30, maximumLength: 30) { [weak self] ack, _, _, _ in
                    let confirmed = ack.map { DevicePairing.verifyAcknowledgement($0, challenge: bytes, secret: key) } ?? false
                    conn.cancel()
                    Task { @MainActor in
                        guard let self, self.connection === conn else { return }
                        self.status = confirmed ? "Paired · battery confirmed by Mac" : "Mac did not authenticate receipt — check key and pairing"
                        if confirmed { self.lastConfirmed = .now }
                    }
                }
            })
        }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(7))
            guard let self, self.connection === conn else { return }
            conn.cancel()
            if self.lastConfirmed.map({ Date().timeIntervalSince($0) > 15 }) ?? true {
                self.status = "No authenticated update · check local network and pairing"
            }
        }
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
                    if !link.hosts.isEmpty {
                        Picker("Mac", selection: $link.selectedHost) {
                            Text("Select your Mac").tag(nil as NWEndpoint?)
                            ForEach(link.hosts, id: \.self) { host in Text(String(describing: host)).tag(Optional(host)) }
                        }
                        Button("Send battery now") { link.sendBattery() }
                    }
                    Button("Remove pairing", role: .destructive) { link.revoke() }
                    Text("Open Settings on your Mac, enable battery sharing, reveal and copy the one-device enrollment key. Paste it here, save, and select your Mac. Keep this app open for fresh battery updates. No email, contacts or location are collected.").font(.footnote).foregroundStyle(.secondary)
                }.padding(22).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 25))
            }.padding(24)
        }.background(LinearGradient(colors: [.black, Color(red: 0.02, green: 0.12, blue: 0.20)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }
}
