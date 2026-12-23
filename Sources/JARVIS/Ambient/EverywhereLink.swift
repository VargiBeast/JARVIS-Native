import Foundation
import Network
import JARVISCore

/// Authenticated local voice remote. The iPhone sends a sealed transcript;
/// the Mac runs it through the existing assistant and returns a sealed reply.
@MainActor
final class EverywhereLink {
    var onTranscript: ((String) async -> String)?
    private var listener: NWListener?
    private weak var battery: BatteryLink?

    func start(registrations battery: BatteryLink) {
        self.battery = battery
        stop()
        do {
            let listener = try NWListener(using: .tcp)
            listener.service = .init(name: Host.current().localizedName ?? "JARVIS Mac", type: EverywhereProtocol.bonjourType)
            listener.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in self?.accept(connection) }
            }
            listener.start(queue: .global(qos: .utility))
            self.listener = listener
        } catch {
            listener = nil
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func accept(_ connection: NWConnection) {
        guard let battery else { connection.cancel(); return }
        let keys = battery.registrations.compactMap { DevicePairing.loadSecret(account: $0.account) }
        guard !keys.isEmpty, let challenge = try? DevicePairing.challenge() else { connection.cancel(); return }
        connection.start(queue: .global(qos: .utility))
        // A silent peer must not hold a connection open forever.
        Task { try? await Task.sleep(for: .seconds(100)); connection.cancel() }
        connection.send(content: challenge, completion: .contentProcessed { [weak self] error in
            guard error == nil else { connection.cancel(); return }
            connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { data, _, _, error in
                guard error == nil, let data, data.count == 4 else { connection.cancel(); return }
                let length = data.reduce(0) { ($0 << 8) | Int($1) }
                guard (28...12_000).contains(length) else { connection.cancel(); return }
                connection.receive(minimumIncompleteLength: length, maximumLength: length) { payload, _, _, error in
                    let request: EverywhereRequest? = payload.flatMap { bytes in
                        for key in keys {
                            if let opened = try? EverywhereProtocol.openRequest(bytes, challenge: challenge, secret: key) {
                                return opened
                            }
                        }
                        return nil
                    }
                    Task { @MainActor in
                        guard let self, error == nil, let request, !request.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                            connection.cancel(); return
                        }
                        // Reject stale or misdated requests in addition to the one-use challenge.
                        guard abs(request.sentAt.timeIntervalSinceNow) < 300 else { connection.cancel(); return }
                        let answer = await self.onTranscript?(String(request.transcript.prefix(2000))) ?? "JARVIS received that."
                        let text = String(answer.prefix(1800))
                        let secret = keys.first { (try? EverywhereProtocol.openRequest(payload ?? Data(), challenge: challenge, secret: $0)) != nil }
                        if let secret, let sealed = try? EverywhereProtocol.sealReply(.init(text: text), challenge: challenge, secret: secret) {
                            let length = UInt32(sealed.count)
                            let prefix = Data([UInt8((length >> 24) & 255), UInt8((length >> 16) & 255), UInt8((length >> 8) & 255), UInt8(length & 255)])
                            connection.send(content: prefix + sealed, completion: .contentProcessed { _ in connection.cancel() })
                        } else {
                            connection.cancel()
                        }
                    }
                }
            }
        })
    }
}
