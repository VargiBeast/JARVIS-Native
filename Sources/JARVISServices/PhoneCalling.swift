import Foundation
import Security

public struct PhoneCallConfiguration: Sendable {
    public let account: String
    let token: String
    public let from: String
    public let to: String

    public init(account: String, token: String, from: String, to: String) throws {
        let account = account.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard account.utf8.count == 34, account.hasPrefix("AC"),
              account.dropFirst(2).allSatisfy({ $0.isASCII && $0.isHexDigit }) else {
            throw PhoneCallError("Enter the Account SID beginning with AC from the Twilio Console.")
        }
        guard !token.isEmpty, token.utf8.count <= 256, token.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw PhoneCallError("Enter the live Auth Token for that account.")
        }
        self.account = account
        self.token = token
        self.from = try Self.number(from, label: "Twilio number")
        self.to = try Self.number(to, label: "Your phone")
        guard self.from != self.to else { throw PhoneCallError("Use different sending and receiving numbers.") }
    }

    private static func number(_ value: String, label: String) throws -> String {
        let compact = value.trimmingCharacters(in: .whitespacesAndNewlines).filter { !" ()-".contains($0) }
        guard (9...16).contains(compact.utf8.count), compact.hasPrefix("+"), !compact.hasPrefix("+0"),
              compact.utf8.dropFirst().allSatisfy({ (48...57).contains($0) }) else {
            throw PhoneCallError("\(label) needs +, country code and number, for example +47 followed by eight digits.")
        }
        return compact
    }

    static func environment(_ env: [String: String]) throws -> Self? {
        let keys = ["TWILIO_ACCOUNT_SID", "TWILIO_AUTH_TOKEN", "JARVIS_CALL_FROM", "JARVIS_CALL_TO"]
        guard keys.contains(where: { env[$0] != nil }) else { return nil }
        return try Self(account: env[keys[0]] ?? "", token: env[keys[1]] ?? "",
                        from: env[keys[2]] ?? "", to: env[keys[3]] ?? "")
    }
}

public struct PhoneCallError: LocalizedError, Sendable {
    private let message: String
    init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// One Keychain record keeps the destination and credentials in sync.
public enum PhoneCallStore {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.jarvis.native.twilio",
         kSecAttrAccount as String: "owner-call"]
    }
    private static func check(_ code: OSStatus) throws {
        guard code == errSecSuccess else { throw PhoneCallError("Could not access Twilio settings in Keychain (\(code)).") }
    }
    public static func saved() throws -> PhoneCallConfiguration? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let bytes = item as? Data, let values = try? JSONDecoder().decode([String].self, from: bytes),
              values.count == 4 else { throw PhoneCallError("Save the Twilio settings again.") }
        return try PhoneCallConfiguration(account: values[0], token: values[1], from: values[2], to: values[3])
    }
    public static func current() throws -> PhoneCallConfiguration? {
        if let saved = try saved() { return saved }
        return try PhoneCallConfiguration.environment(ProcessInfo.processInfo.environment)
    }
    public static func save(account: String, token: String, from: String, to: String) throws {
        var secret = token
        if token.isEmpty, let old = try saved(), old.account == account.trimmingCharacters(in: .whitespacesAndNewlines) {
            secret = old.token
        }
        let c = try PhoneCallConfiguration(account: account, token: secret, from: from, to: to)
        let data = try JSONEncoder().encode([c.account, c.token, c.from, c.to])
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            try check(SecItemAdd(item as CFDictionary, nil))
        } else { try check(status) }
    }
    public static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }
}

public enum PhoneCallService {
    private static func encoded(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
    static func request(_ c: PhoneCallConfiguration, checkOnly: Bool, webhook: URL? = nil) throws -> URLRequest {
        let endpoint = checkOnly ? "IncomingPhoneNumbers.json?PhoneNumber=\(encoded(c.from))" : "Calls.json"
        guard let url = URL(string: "https://api.twilio.com/2010-04-01/Accounts/\(c.account)/\(endpoint)") else {
            throw PhoneCallError("Invalid Twilio configuration.")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        let credentials = Data("\(c.account):\(c.token)".utf8).base64EncodedString()
        request.setValue("Basic \(credentials)", forHTTPHeaderField: "Authorization")
        if !checkOnly {
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            let fields = [
                ("To", c.to), ("From", c.from),
                webhook.map { ("Url", $0.absoluteString) } ?? ("Twiml", "<Response><Say>Hello boss. This is JARVIS. Your phone connection is online.</Say></Response>"),
                ("Timeout", "25")
            ]
            request.httpBody = Data((fields + (webhook == nil ? [] : [("Method", "POST")])).map { $0.0 + "=" + encoded($0.1) }.joined(separator: "&").utf8)
        }
        return request
    }
    static func validate(_ data: Data, status: Int, checking: String?) throws {
        let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (200...299).contains(status) else {
            let code = body["code"] as? Int ?? status
            let guidance: String
            switch code {
            case 20003, 401: guidance = "Check the live Account SID and Auth Token belong to the same account."
            case 21219: guidance = "Verify your destination in Twilio Verified Caller IDs before using a trial account."
            case 21215, 21216: guidance = "Check Voice Geographic Permissions and trial restrictions for the destination country."
            case 21212, 21210, 21217: guidance = "Check the From number belongs to this account and supports Voice."
            case 21211, 21214: guidance = "Check the destination and country code."
            case 20429, 429: guidance = "Request limit reached. Wait before trying again."
            default: guidance = "Check Twilio Console logs and account status before retrying."
            }
            throw PhoneCallError("Twilio \(code). \(guidance)")
        }
        if let checking {
            guard let rows = body["incoming_phone_numbers"] as? [[String: Any]],
                  let row = rows.first(where: { $0["phone_number"] as? String == checking }) else {
                throw PhoneCallError("That From number was not found on this account. Check Active Numbers in Twilio.")
            }
            let capabilities = row["capabilities"] as? [String: Any]
            guard (capabilities?["voice"] as? Bool ?? capabilities?["Voice"] as? Bool) == true else {
                throw PhoneCallError("Voice capability was not confirmed. Choose a Twilio number that supports Voice.")
            }
        } else {
            guard let sid = body["sid"] as? String, sid.utf8.count == 34, sid.hasPrefix("CA"),
                  sid.dropFirst(2).allSatisfy({ $0.isASCII && $0.isHexDigit }),
                  let state = body["status"] as? String,
                  ["queued", "ringing", "in-progress", "completed", "initiated"].contains(state) else {
                throw PhoneCallError("Twilio did not confirm an accepted call. Check the call log before retrying.")
            }
        }
    }
    private static func send(_ c: PhoneCallConfiguration, checkOnly: Bool, webhook: URL? = nil) async throws {
        let request = try Self.request(c, checkOnly: checkOnly, webhook: webhook)
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        let session = URLSession(configuration: config, delegate: CallNoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        try Task.checkCancellation()
        let result: (Data, URLResponse)
        do { result = try await session.data(for: request) }
        catch {
            throw PhoneCallError(checkOnly ? "Could not reach Twilio. Check your connection." : "Call status unknown. Check Twilio call logs before retrying.")
        }
        guard let http = result.1 as? HTTPURLResponse else { throw PhoneCallError("Unexpected Twilio response.") }
        try validate(result.0, status: http.statusCode, checking: checkOnly ? c.from : nil)
    }
    public static func checkConnection(_ configuration: PhoneCallConfiguration) async throws {
        try await send(configuration, checkOnly: true)
    }
    public static func call(_ configuration: PhoneCallConfiguration, webhook: URL? = nil) async throws {
        if let webhook {
            guard webhook.scheme == "https", webhook.host != nil, webhook.user == nil, webhook.password == nil,
                  webhook.path == "/voice/out", webhook.query == nil, webhook.fragment == nil else {
                throw PhoneCallError("Invalid remote voice webhook.")
            }
        }
        try await send(configuration, checkOnly: false, webhook: webhook)
    }

    public static func sendSMS(_ c: PhoneCallConfiguration, text: String) async throws {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty, body.count <= 480,
              let url = URL(string: "https://api.twilio.com/2010-04-01/Accounts/\(c.account)/Messages.json") else {
            throw PhoneCallError("Enter a message of up to 480 characters.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("Basic " + Data("\(c.account):\(c.token)".utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data([("To", c.to), ("From", c.from), ("Body", body)].map { $0.0 + "=" + encoded($0.1) }.joined(separator: "&").utf8)
        let session = URLSession(configuration: .ephemeral, delegate: CallNoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sid = result["sid"] as? String, sid.hasPrefix("SM") else {
            throw PhoneCallError("Twilio did not confirm the SMS. Check message logs, SMS capability and country permissions.")
        }
    }

    public static func remoteConfiguration(_ c: PhoneCallConfiguration, origin: String, pin: String, host: String, model: String, health: String) throws -> Data {
        try JSONEncoder().encode(["account": c.account, "token": c.token, "number": c.from, "owner": c.to,
                                  "public": origin, "pin": pin, "ollama": host, "model": model, "health": health])
    }
}

private final class CallNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
