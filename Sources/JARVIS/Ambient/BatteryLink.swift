import Combine
import Foundation
import Network
import JARVISCore
import JARVISServices

/// Pairing tokens are independent credentials stored in Keychain. A token can
/// enroll one installation UUID; only that UUID may use it afterwards.
@MainActor
final class BatteryLink: ObservableObject {
    @Published private(set) var secret: String?
    @Published private(set) var status = "Sharing disabled"
    @Published private(set) var devices: [UUID: PhoneBatterySnapshot] = [:]
    @Published private(set) var registrations: [DeviceRegistration] = []
    private var listener: NWListener?
    private var connections: [UUID: NWConnection] = [:]
    private var revision = UUID()
    private let registryKey = "jarvis.device.registry.v2"
    private let readingsKey = "jarvis.device.lastReports.v1"
    private var enabled = false
    private var retryTask: Task<Void, Never>?
    private var retry = BatteryRetry()
    var sharingActive: Bool { enabled && listener != nil }
    var current: PhoneBatterySnapshot? { freshDevices.first }
    var freshDevices: [PhoneBatterySnapshot] {
        guard sharingActive else { return [] }
        return devices.values.filter { $0.isCurrent() }.sorted { $0.observedAt > $1.observedAt }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: registryKey),
           let saved = try? JSONDecoder().decode([DeviceRegistration].self, from: data) {
            registrations = Array(saved.prefix(16)).filter { DevicePairing.loadSecret(account: $0.account) != nil }
        } else if let old = DevicePairing.loadSecret(account: "mac") {
            // Migrate an old shared token into a single-device enrollment.
            let row = DeviceRegistration(id: UUID(), deviceID: nil, name: "Previous pairing", enrolledAt: nil)
            if (try? DevicePairing.saveSecret(old, account: row.account)) != nil {
                registrations = [row]; persist()
                DevicePairing.deleteSecret(account: "mac")
            }
        }
        if let data = UserDefaults.standard.data(forKey: readingsKey),
           let saved = try? JSONDecoder().decode([PhoneBatterySnapshot].self, from: data) {
            let ids = Set(registrations.compactMap(\.deviceID))
            for report in saved.prefix(16) where ids.contains(report.deviceID) && report.validReading {
                devices[report.deviceID] = report
            }
        }
        updatePendingSecret()
    }
    private func persistReadings() {
        if let data = try? JSONEncoder().encode(Array(devices.values.prefix(16))) {
            UserDefaults.standard.set(data, forKey: readingsKey)
        }
    }
    private func persist() {
        if let data = try? JSONEncoder().encode(registrations) { UserDefaults.standard.set(data, forKey: registryKey) }
    }
    private func updatePendingSecret() {
        secret = registrations.first(where: { $0.deviceID == nil }).flatMap { DevicePairing.loadSecret(account: $0.account) }
    }
    func addEnrollment() {
        if secret != nil { return } // one pending credential at a time
        guard registrations.count < 16 else { status = "Device limit reached. Remove an old device first."; return }
        do {
            let row = DeviceRegistration(id: UUID(), deviceID: nil, name: "Waiting for iPhone", enrolledAt: nil)
            let token = try DevicePairing.newSecret()
            try DevicePairing.saveSecret(token, account: row.account)
            registrations.append(row); persist(); updatePendingSecret()
            status = "Pairing key ready · open companion"
        } catch { status = error.localizedDescription }
    }
    func enable() {
        enabled = true; retryTask?.cancel(); retryTask = nil
        guard listener == nil else { return }
        DiagnosticLog.shared.record(.phoneListenerStarting)
        if registrations.isEmpty { addEnrollment() }
        guard !registrations.isEmpty else { return }
        do {
            let parameters = NWParameters.tcp
            parameters.acceptLocalOnly = true
            // Mac Studio may use Ethernet on the same LAN. Authentication is
            // independent of the network interface; Bonjour is local discovery.
            let next = try NWListener(using: parameters)
            next.service = .init(name: Host.current().localizedName ?? "JARVIS Mac", type: "_jarvis-bat._tcp")
            let token = revision
            next.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self, self.revision == token else { return }
                    switch state {
                    case .ready: self.retry.succeeded(); self.status = "Ready for paired iPhone"; DiagnosticLog.shared.record(.phoneListenerReady)
                    case .failed(let e): self.listenerFailed(code: (e as NSError).code)
                    case .waiting: self.status = "Waiting for local network"; DiagnosticLog.shared.record(.phoneOffline, .warning)
                    default: break
                    }
                }
            }
            next.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in
                    guard let self, self.revision == token else { connection.cancel(); return }
                    self.accept(connection)
                }
            }
            listener = next; status = "Starting local sharing"; next.start(queue: .global(qos: .utility))
        } catch { listenerFailed(code: (error as NSError).code) }
    }
    private func listenerFailed(code: Int) {
        revision = UUID(); listener?.cancel(); listener = nil
        connections.values.forEach { $0.cancel() }; connections.removeAll()
        DiagnosticLog.shared.record(.phoneListenerError, .warning, value: code)
        guard enabled else { return }
        retry.failed(); status = "Local listener unavailable · retrying"
        retryTask?.cancel()
        retryTask = Task { [weak self] in
            guard let self else { return }
            do { try await Task.sleep(for: .seconds(self.retry.delay)) } catch { return }
            if self.enabled { self.enable() }
        }
    }
    func stop() {
        enabled = false; retryTask?.cancel(); retryTask = nil
        revision = UUID(); listener?.cancel(); listener = nil
        connections.values.forEach { $0.cancel() }; connections.removeAll()
        persistReadings()
        status = "Sharing disabled"
        DiagnosticLog.shared.record(.phoneStopped)
    }
    func revoke(_ id: UUID) {
        guard let row = registrations.first(where: { $0.id == id }) else { return }
        DevicePairing.deleteSecret(account: row.account)
        registrations.removeAll { $0.id == id }
        if let deviceID = row.deviceID { devices.removeValue(forKey: deviceID) }
        persist(); persistReadings(); updatePendingSecret()
        status = "Pairing removed"
        DiagnosticLog.shared.record(.phoneRevoked)
    }
    func revoke() {
        stop()
        for row in registrations { DevicePairing.deleteSecret(account: row.account) }
        DevicePairing.deleteSecret(account: "mac")
        registrations = []; devices.removeAll(); persist(); persistReadings(); secret = nil
        DiagnosticLog.shared.record(.phoneRevoked)
    }
    private struct KeyCandidate: Sendable {
        let id: UUID
        let key: String
    }
    private func accept(_ connection: NWConnection) {
        let keys = registrations.compactMap { row in DevicePairing.loadSecret(account: row.account).map { KeyCandidate(id: row.id, key: $0) } }
        guard connections.count < 8, !keys.isEmpty, let challenge = try? DevicePairing.challenge() else { connection.cancel(); return }
        let id = UUID(), token = revision
        connections[id] = connection
        DiagnosticLog.shared.record(.phoneConnected, session: id)
        connection.start(queue: .global(qos: .utility))
        connection.send(content: challenge, completion: .contentProcessed { [weak self] error in
            guard error == nil else { Task { @MainActor in self?.finish(id) }; return }
            connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] data, _, _, error in
                guard error == nil, let data, data.count == 4 else { Task { @MainActor in self?.finish(id) }; return }
                let length = data.reduce(0) { ($0 << 8) | Int($1) }
                guard (28...4096).contains(length) else { Task { @MainActor in self?.finish(id) }; return }
                connection.receive(minimumIncompleteLength: length, maximumLength: length) { [weak self] data, _, _, error in
                    let decoded: (KeyCandidate, PhoneBatterySnapshot)? = data.flatMap { payload in
                        for candidate in keys {
                            if let report = try? DevicePairing.open(payload, challenge: challenge, secret: candidate.key) {
                                return (candidate, report)
                            }
                        }
                        return nil
                    }
                    Task { @MainActor in
                        guard let self, self.revision == token, self.connections[id] != nil else { connection.cancel(); return }
                        guard error == nil, let (candidate, report) = decoded,
                              let index = DeviceRegistration.acceptedIndex(slot: candidate.id, device: report.deviceID, in: self.registrations) else {
                            DiagnosticLog.shared.record(.phoneRejected, .warning, session: id)
                            self.finish(id); return
                        }
                        // Bind the secret only after successful authentication. A
                        // revoked slot cannot complete an in-flight connection.
                        if self.registrations[index].deviceID == nil {
                            self.registrations[index].deviceID = report.deviceID
                            self.registrations[index].name = report.deviceName
                            self.registrations[index].enrolledAt = .now
                            self.persist(); self.updatePendingSecret()
                            DiagnosticLog.shared.record(.phoneEnrolled, session: id)
                        }
                        // Never replace a newer authenticated reading with an out-of-order report.
                        if self.devices[report.deviceID].map({ $0.observedAt <= report.observedAt }) ?? true {
                            self.devices[report.deviceID] = report
                            self.persistReadings()
                        }
                        self.status = "Authenticated battery report received"
                        DiagnosticLog.shared.record(.phoneReport, session: id)
                        if let ack = try? DevicePairing.acknowledgement(challenge: challenge, secret: candidate.key) {
                            connection.send(content: ack, completion: .contentProcessed { [weak self] _ in
                                Task { @MainActor in self?.finish(id) }
                            })
                        } else { self.finish(id) }
                    }
                }
            }
        })
        Task { [weak self] in try? await Task.sleep(for: .seconds(7)); self?.finish(id) }
    }
    private func finish(_ id: UUID) { connections.removeValue(forKey: id)?.cancel() }

    func presentation() -> HUDPresentation {
        let reports = devices.values.sorted { $0.observedAt > $1.observedAt }
        if reports.count == 1, let report = reports.first { return report.presentation(forceStale: !sharingActive) }
        guard !reports.isEmpty else {
            return .unavailable(.phoneBattery, registrations.isEmpty ? "No enrolled iPhone. Enable local sharing and pair the companion in Settings." : "No authenticated battery report yet. Keep both devices on the same local network. iOS background updates are opportunistic.")
        }
        let cards = reports.prefix(8).map { $0.presentation(forceStale: !sharingActive) }
        return .init(topic: .phoneBattery, subtitle: "\(freshDevices.count) current · \(reports.count - freshDevices.count) stale",
                     speech: String(cards.map(\.speech).joined(separator: " ").prefix(4000)),
                     entries: zip(reports.prefix(8), cards).map { report, card in
                         .init(id: report.deviceID.uuidString, title: report.deviceName, subtitle: "\(report.percent)% · " + (card.unavailable ? "Last known · stale" : "Current"),
                               detail: (report.charging ? "Charging" : "Not charging") + " at " + report.observedAt.formatted(date: .abbreviated, time: .standard))
                     }, observedAt: reports.first?.observedAt ?? .now, unavailable: freshDevices.isEmpty)
    }
}
