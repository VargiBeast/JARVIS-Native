import Foundation
import CryptoKit
import Security

/// A high-entropy secret transferred by the user, never advertised on the network.
public enum DevicePairing {
    public static func newSecret() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw PairingError.crypto }
        return Data(bytes).base64EncodedString()
    }
    public static func valid(_ secret: String) -> Bool { Data(base64Encoded: secret)?.count == 32 }
    public static func challenge() throws -> Data {
        guard let data = Data(base64Encoded: try newSecret()) else { throw PairingError.crypto }; return data
    }
    public static func seal(_ report: PhoneBatterySnapshot, challenge: Data, secret: String) throws -> Data {
        guard challenge.count == 32, let data = Data(base64Encoded: secret), data.count == 32 else { throw PairingError.crypto }
        let box = try AES.GCM.seal(JSONEncoder().encode(report), using: SymmetricKey(data: data), authenticating: challenge)
        guard let combined = box.combined else { throw PairingError.crypto }; return combined
    }
    public static func open(_ payload: Data, challenge: Data, secret: String) throws -> PhoneBatterySnapshot {
        guard (28...4096).contains(payload.count), challenge.count == 32, let data = Data(base64Encoded: secret), data.count == 32 else { throw PairingError.crypto }
        let plain = try AES.GCM.open(AES.GCM.SealedBox(combined: payload), using: SymmetricKey(data: data), authenticating: challenge)
        let report = try JSONDecoder().decode(PhoneBatterySnapshot.self, from: plain)
        guard report.isCurrent() else { throw PairingError.stale }
        return report
    }
    /// The Mac acknowledges a successfully stored report under a separate
    /// authenticated-data domain. The phone must verify this before claiming
    /// that the Mac actually received the battery report.
    public static func acknowledgement(challenge: Data, secret: String) throws -> Data {
        guard challenge.count == 32, let data = Data(base64Encoded: secret), data.count == 32 else { throw PairingError.crypto }
        let box = try AES.GCM.seal(Data([0x4F, 0x4B]), using: SymmetricKey(data: data), authenticating: challenge + Data([0xA1]))
        guard let combined = box.combined, combined.count == 30 else { throw PairingError.crypto }
        return combined
    }
    public static func verifyAcknowledgement(_ payload: Data, challenge: Data, secret: String) -> Bool {
        guard payload.count == 30, challenge.count == 32, let data = Data(base64Encoded: secret), data.count == 32 else { return false }
        guard let box = try? AES.GCM.SealedBox(combined: payload),
              let plain = try? AES.GCM.open(box, using: SymmetricKey(data: data), authenticating: challenge + Data([0xA1])) else { return false }
        return plain == Data([0x4F, 0x4B])
    }

    public static func loadSecret(account: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.jarvis.device-pairing", kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess, let data = result as? Data,
              let secret = String(data: data, encoding: .utf8), valid(secret) else { return nil }
        return secret
    }
    public static func saveSecret(_ secret: String, account: String) throws {
        guard valid(secret) else { throw PairingError.crypto }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.jarvis.device-pairing", kSecAttrAccount as String: account]
        var attrs: [String: Any] = [kSecValueData as String: Data(secret.utf8)]
        #if os(iOS)
        attrs[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        #endif
        let result = SecItemUpdate(q as CFDictionary, attrs as CFDictionary)
        if result == errSecSuccess { return }
        guard result == errSecItemNotFound, SecItemAdd(q.merging(attrs) { _, new in new } as CFDictionary, nil) == errSecSuccess else { throw PairingError.storage }
    }
    public static func deleteSecret(account: String) {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.jarvis.device-pairing", kSecAttrAccount as String: account] as CFDictionary)
    }
}
public enum PairingError: LocalizedError {
    case crypto, stale, storage, closed
    public var errorDescription: String? {
        switch self { case .crypto: "Invalid pairing or authenticated message."; case .stale: "Expired battery report."; case .storage: "Could not save pairing to Keychain."; case .closed: "The connection closed." }
    }
}
