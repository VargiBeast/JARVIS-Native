import Combine
import Foundation
import Network
import JARVISCore

/// Bonjour advertises an opt-in read-only endpoint. Each connection gets a fresh
/// challenge; the payload is AES-GCM authenticated/encrypted and replay-bound.
@MainActor
final class BatteryLink: ObservableObject {
    @Published private(set) var secret: String? = DevicePairing.loadSecret(account: "mac")
    @Published private(set) var status = "Sharing disabled"
    @Published private(set) var devices: [UUID: PhoneBatterySnapshot] = [:]
    private var listener: NWListener?
    private var connections: [UUID: NWConnection] = [:]
    private var revision = UUID()
    var current: PhoneBatterySnapshot? {
        devices.values.filter { $0.isCurrent() }.max { $0.observedAt < $1.observedAt }
    }
    func enable() {
        guard listener == nil else { return }
        do {
            if secret == nil { let key = try DevicePairing.newSecret(); try DevicePairing.saveSecret(key, account: "mac"); secret = key }
            let parameters = NWParameters.tcp
            // The Mac may use Ethernet (e.g. Mac Studio) on the same LAN.
            let next = try NWListener(using: parameters)
            next.service = .init(name: Host.current().localizedName ?? "JARVIS Mac", type: "_jarvis-bat._tcp")
            let token = revision
            next.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self, self.revision == token else { return }
                    switch state {
                    case .ready: self.status = "Ready for paired iPhone"
                    case .failed(let e): self.stop(); self.status = e.localizedDescription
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
        } catch { status = error.localizedDescription }
    }
    func stop() {
        revision = UUID(); listener?.cancel(); listener = nil
        connections.values.forEach { $0.cancel() }; connections.removeAll(); devices.removeAll()
        status = "Sharing disabled"
    }
    func revoke() { stop(); DevicePairing.deleteSecret(account: "mac"); secret = nil }
    private func accept(_ connection: NWConnection) {
        guard connections.count < 8, let key = secret, let challenge = try? DevicePairing.challenge() else { connection.cancel(); return }
        let id = UUID(), token = revision
        connections[id] = connection
        connection.start(queue: .global(qos: .utility))
        connection.send(content: challenge, completion: .contentProcessed { [weak self] error in
            guard error == nil else { Task { @MainActor in self?.finish(id) }; return }
            connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] data, _, _, error in
                guard error == nil, let data, data.count == 4 else { Task { @MainActor in self?.finish(id) }; return }
                let length = data.reduce(0) { ($0 << 8) | Int($1) }
                guard (28...4096).contains(length) else { Task { @MainActor in self?.finish(id) }; return }
                connection.receive(minimumIncompleteLength: length, maximumLength: length) { [weak self] data, _, _, error in
                    let report = data.flatMap { try? DevicePairing.open($0, challenge: challenge, secret: key) }
                    Task { @MainActor in
                        guard let self, self.revision == token, self.connections[id] != nil else { connection.cancel(); return }
                        if error == nil, let report {
                            self.devices = self.devices.filter { $0.value.isCurrent() }
                            if self.devices.count < 16 || self.devices[report.deviceID] != nil {
                                self.devices[report.deviceID] = report
                                self.status = "Authenticated battery report received"
                                if let ack = try? DevicePairing.acknowledgement(challenge: challenge, secret: key) {
                                    connection.send(content: ack, completion: .contentProcessed { [weak self] _ in
                                        Task { @MainActor in self?.finish(id) }
                                    })
                                    return
                                }
                            }
                        }
                        self.finish(id)
                    }
                }
            }
        })
        Task { [weak self] in try? await Task.sleep(for: .seconds(7)); self?.finish(id) }
    }
    private func finish(_ id: UUID) { connections.removeValue(forKey: id)?.cancel() }
}
