import Foundation
import Security

/// Free SIP identities are deliberately limited to the Linphone account domain.
/// No PSTN gateway, arbitrary URI or numeric carrier destination is accepted.
public struct PhoneCallConfiguration: Sendable {
    public let account: String
    public let owner: String
    public let password: String
    public let pin: String
    public init(account: String, owner: String, password: String, pin: String) throws {
        func username(_ raw: String) throws -> String {
            var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.hasPrefix("sip:") { s = String(s.dropFirst(4)) }
            if s.hasSuffix("@sip.linphone.org") { s = String(s.dropLast("@sip.linphone.org".count)) }
            guard s.range(of: #"^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$"#, options: .regularExpression) != nil else {
                throw PhoneCallError("Use your Linphone username or username@sip.linphone.org.")
            }
            return s
        }
        self.account = try username(account)
        self.owner = try username(owner)
        guard self.owner != self.account, !password.isEmpty, password.utf8.count <= 512,
              !password.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              (6...8).contains(pin.count), pin.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            throw PhoneCallError("Enter two distinct Linphone accounts, the JARVIS account password and a 6–8 digit PIN.")
        }
        self.password = password
        self.pin = pin
    }
}

public struct PhoneCallError: LocalizedError, Sendable {
    private let message: String
    public init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

public enum PhoneCallStore {
    private static var query: [String: Any] {
        [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:"com.jarvis.native.sip",
         kSecAttrAccount as String:"owner-phone"]
    }
    public static func saved() throws -> PhoneCallConfiguration? {
        var q=query
        q[kSecReturnData as String]=true; q[kSecMatchLimit as String]=kSecMatchLimitOne
        var result: CFTypeRef?
        let status=SecItemCopyMatching(q as CFDictionary,&result)
        if status==errSecItemNotFound { return nil }
        guard status==errSecSuccess, let data=result as? Data,
              let row=try? JSONDecoder().decode([String].self,from:data), row.count==4 else {
            throw PhoneCallError("Could not read Linphone settings. Save the account again.")
        }
        return try .init(account:row[0],owner:row[1],password:row[2],pin:row[3])
    }
    public static func save(account: String, owner: String, password: String, pin: String) throws {
        let previous=try saved()
        let same=previous?.account==account || previous.map { account == $0.account+"@sip.linphone.org" } == true
        let c=try PhoneCallConfiguration(account:account,owner:owner,
                                         password:password.isEmpty && same ? previous?.password ?? "" : password,
                                         pin:pin.isEmpty ? previous?.pin ?? "" : pin)
        let bytes=try JSONEncoder().encode([c.account,c.owner,c.password,c.pin])
        let value: [String:Any]=[kSecValueData as String:bytes]
        var status=SecItemUpdate(query as CFDictionary,value as CFDictionary)
        if status==errSecItemNotFound { status=SecItemAdd(query.merging(value){_,new in new} as CFDictionary,nil) }
        guard status==errSecSuccess else { throw PhoneCallError("Could not save Linphone credentials in Keychain.") }
    }
    public static func remove() throws {
        let status=SecItemDelete(query as CFDictionary)
        guard status==errSecSuccess || status==errSecItemNotFound else {
            throw PhoneCallError("Could not remove Linphone credentials.")
        }
    }
}
