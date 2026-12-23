import CryptoKit
import Foundation

public struct EverywhereRequest: Codable, Equatable, Sendable {
    public var deviceID: UUID
    public var transcript: String
    public var sentAt: Date
    public init(deviceID: UUID, transcript: String, sentAt: Date = .now) {
        self.deviceID = deviceID
        self.transcript = transcript
        self.sentAt = sentAt
    }
}

public struct EverywhereReply: Codable, Equatable, Sendable {
    public var text: String
    public var spoken: Bool
    public init(text: String, spoken: Bool = true) {
        self.text = text
        self.spoken = spoken
    }
}

/// Voice-remote payloads reuse the companion pairing secret. A distinct
/// authenticated-data tag keeps battery reports and remote speech apart.
public enum EverywhereProtocol {
    public static let requestTag = Data("JARVIS-EVERYWHERE-REQ".utf8)
    public static let replyTag = Data("JARVIS-EVERYWHERE-REP".utf8)
    public static let bonjourType = "_jarvis-voice._tcp"

    public static func sealRequest(_ request: EverywhereRequest, challenge: Data, secret: String) throws -> Data {
        let payload = try JSONEncoder().encode(request)
        return try seal(payload, challenge: challenge, secret: secret, tag: requestTag)
    }

    public static func openRequest(_ payload: Data, challenge: Data, secret: String) throws -> EverywhereRequest {
        let plain = try open(payload, challenge: challenge, secret: secret, tag: requestTag)
        return try JSONDecoder().decode(EverywhereRequest.self, from: plain)
    }

    public static func sealReply(_ reply: EverywhereReply, challenge: Data, secret: String) throws -> Data {
        try seal(try JSONEncoder().encode(reply), challenge: challenge, secret: secret, tag: replyTag)
    }

    public static func openReply(_ payload: Data, challenge: Data, secret: String) throws -> EverywhereReply {
        try JSONDecoder().decode(EverywhereReply.self, from: open(payload, challenge: challenge, secret: secret, tag: replyTag))
    }

    private static func seal(_ payload: Data, challenge: Data, secret: String, tag: Data) throws -> Data {
        guard challenge.count == 32, let key = Data(base64Encoded: secret), key.count == 32, payload.count <= 8_000 else {
            throw PairingError.crypto
        }
        let box = try AES.GCM.seal(payload, using: SymmetricKey(data: key), authenticating: challenge + tag)
        guard let combined = box.combined else { throw PairingError.crypto }
        return combined
    }

    private static func open(_ payload: Data, challenge: Data, secret: String, tag: Data) throws -> Data {
        guard challenge.count == 32, let key = Data(base64Encoded: secret), key.count == 32 else { throw PairingError.crypto }
        return try AES.GCM.open(AES.GCM.SealedBox(combined: payload), using: SymmetricKey(data: key), authenticating: challenge + tag)
    }
}
