import Foundation
import Network
import JARVISCore

/// The paired iPhone's way in. Every message is sealed with the pairing key and a one-use challenge,
/// so it is as safe over a private network away from home as it is on the home network.
@MainActor
final class EverywhereLink {
    var onTranscript: ((String) async -> String)?
    /// The second value tells whether the device is the one that was enrolled with this key.
    var onRequest: ((RemoteRequest, Bool) async -> RemoteState)?
    private var listener: NWListener?
    private weak var battery: BatteryLink?
    private var open = 0

    private struct Key: Sendable {
        let device: UUID?
        let secret: String
    }

    func start(registrations battery: BatteryLink) {
        self.battery = battery
        stop()
        listen(on: NWEndpoint.Port(rawValue: RemoteWire.port))
    }

    private func listen(on port: NWEndpoint.Port?) {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        guard let next = try? (port.map { try NWListener(using: parameters, on: $0) } ?? NWListener(using: parameters)) else { return }
        next.service = .init(name: Host.current().localizedName ?? "JARVIS Mac", type: EverywhereProtocol.bonjourType)
        next.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in self?.accept(connection) }
        }
        next.stateUpdateHandler = { [weak self, weak next] state in
            guard case .failed = state else { return }
            Task { @MainActor in
                guard let self, let next, self.listener === next else { return }
                next.cancel(); self.listener = nil
                // If something else holds the fixed port, the home network still works on any free one.
                if port != nil { self.listen(on: nil) }
            }
        }
        listener = next
        next.start(queue: .global(qos: .utility))
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func accept(_ connection: NWConnection) {
        let keys = (battery?.registrations ?? []).compactMap { row in DevicePairing.loadSecret(account: row.account).map { Key(device: row.deviceID, secret: $0) } }
        guard open < 8, !keys.isEmpty, let challenge = try? DevicePairing.challenge() else { connection.cancel(); return }
        open += 1
        connection.start(queue: .global(qos: .utility))
        Task { [weak self] in
            await self?.serve(connection, keys: keys, challenge: challenge)
            connection.cancel()
            self?.open -= 1
        }
    }

    private func serve(_ connection: NWConnection, keys: [Key], challenge: Data) async {
        // Strangers can connect but not speak, so they are dropped quickly.
        let patience = Task { try await Task.sleep(for: .seconds(12)); connection.cancel() }
        defer { patience.cancel() }
        guard (try? await RemoteWire.write(challenge, to: connection)) != nil,
              let payload = try? await RemoteWire.readFrame(connection, limit: 12_000) else { return }
        for key in keys {
            if let request = try? RemoteCrypto.openRequest(payload, challenge: challenge, secret: key.secret) {
                guard abs(request.sentAt.timeIntervalSinceNow) < 120 else { return }
                patience.cancel()
                let state = await onRequest?(request, key.device == request.deviceID) ?? RemoteState(text: "JARVIS is not ready on the Mac.")
                guard let sealed = try? RemoteCrypto.sealState(state, challenge: challenge, secret: key.secret) else { return }
                try? await RemoteWire.write(RemoteWire.frame(sealed), to: connection)
                return
            }
            // Companions from before version 3 only send words.
            if let request = try? EverywhereProtocol.openRequest(payload, challenge: challenge, secret: key.secret) {
                let words = request.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                guard abs(request.sentAt.timeIntervalSinceNow) < 300, !words.isEmpty else { return }
                patience.cancel()
                let answer = await onTranscript?(String(words.prefix(2000))) ?? "JARVIS received that."
                guard let sealed = try? EverywhereProtocol.sealReply(.init(text: String(answer.prefix(1800))), challenge: challenge, secret: key.secret) else { return }
                try? await RemoteWire.write(RemoteWire.frame(sealed), to: connection)
                return
            }
        }
    }
}
