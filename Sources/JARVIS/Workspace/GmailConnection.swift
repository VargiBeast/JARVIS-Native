import AppKit
import Combine
import CryptoKit
import Foundation
import Network
import Security
import JARVISCore

private struct GmailCredential: Codable, Sendable {
    let clientID: String
    let clientSecret: String
    var refreshToken: String
    var accessToken: String
    var expires: Date
    var email: String
}

private enum GmailVault {
    static let service = "com.jarvis.native.gmail"
    static func load() -> GmailCredential? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: "desktop",
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(GmailCredential.self, from: data)
    }
    static func save(_ value: GmailCredential) throws {
        let data = try JSONEncoder().encode(value)
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: "desktop"]
        let attributes: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = query
            item[kSecValueData as String] = data
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else {
                throw WorkspaceFailure("Could not save Gmail credentials in Keychain.")
            }
        } else if status != errSecSuccess { throw WorkspaceFailure("Could not update Gmail Keychain credentials.") }
    }
    static func delete() throws {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service, kSecAttrAccount as String: "desktop"]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw WorkspaceFailure("Could not remove Gmail credentials from Keychain.")
        }
    }
}

@MainActor
final class GmailConnection: ObservableObject {
    @Published private(set) var email: String?
    @Published private(set) var connecting = false
    @Published var error: String?
    private var credential: GmailCredential?
    private var signIn: Task<Void, Never>?
    private var generation = UUID()
    var connected: Bool { credential != nil }

    init() {
        credential = GmailVault.load()
        email = credential?.email
    }

    func connect(clientID: String, clientSecret: String, onConnected: @escaping @MainActor () -> Void) {
        guard !connecting, !connected else { return }
        let id = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = clientSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard id.hasSuffix(".apps.googleusercontent.com"), !secret.isEmpty else {
            error = "Enter your Google desktop OAuth client ID and client secret."
            return
        }
        connecting = true; error = nil
        generation = UUID()
        let attempt = generation
        signIn = Task { [weak self] in
            guard let self else { return }
            defer { if self.generation == attempt { self.connecting = false } }
            do {
                let auth = try await GmailOAuth.authorize(clientID: id)
                let token = try await GmailAPI.token(["client_id": id, "client_secret": secret,
                    "code": auth.code, "code_verifier": auth.verifier,
                    "redirect_uri": auth.redirect, "grant_type": "authorization_code"])
                guard let refresh = token.refresh_token else {
                    throw WorkspaceFailure("Google did not issue an offline token. Reconnect and approve Gmail access.")
                }
                let profile = try await GmailAPI.profile(token.access_token)
                try Task.checkCancellation()
                guard self.generation == attempt else { return }
                let value = GmailCredential(clientID: id, clientSecret: secret, refreshToken: refresh,
                    accessToken: token.access_token, expires: Date().addingTimeInterval(Double(token.expires_in)),
                    email: profile)
                try GmailVault.save(value)
                self.credential = value
                self.email = profile
                onConnected()
            } catch {
                guard !Task.isCancelled, self.generation == attempt else { return }
                self.error = error.localizedDescription
            }
        }
    }

    func cancelConnect() {
        generation = UUID()
        signIn?.cancel(); signIn = nil
        connecting = false
    }

    func disconnect() {
        cancelConnect()
        do { try GmailVault.delete(); credential = nil; email = nil; error = nil }
        catch { self.error = error.localizedDescription }
    }

    func recent() async throws -> [WorkspaceRow] {
        guard var value = credential else { return [] }
        let attempt = generation
        if value.expires.timeIntervalSinceNow < 90 {
            let token = try await GmailAPI.token(["client_id": value.clientID, "client_secret": value.clientSecret,
                "refresh_token": value.refreshToken, "grant_type": "refresh_token"])
            try Task.checkCancellation()
            guard generation == attempt else { throw CancellationError() }
            value.accessToken = token.access_token
            value.expires = Date().addingTimeInterval(Double(token.expires_in))
            if let refresh = token.refresh_token { value.refreshToken = refresh }
            try GmailVault.save(value)
            credential = value
        }
        let rows = try await GmailAPI.recent(value.accessToken)
        try Task.checkCancellation()
        guard generation == attempt else { throw CancellationError() }
        return rows
    }
}

private enum GmailOAuth {
    struct Authorization: Sendable { let code: String; let verifier: String; let redirect: String }
    enum Event: Sendable { case ready(UInt16), code(String), failure(String) }
    static func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    static func random() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = bytes.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        guard status == errSecSuccess else { throw WorkspaceFailure("Could not create secure OAuth challenge.") }
        return base64url(Data(bytes))
    }

    @MainActor static func authorize(clientID: String) async throws -> Authorization {
        let verifier = try random(), state = try random()
        let challenge = base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        let pair = AsyncStream<Event>.makeStream()
        let continuation = pair.continuation
        listener.stateUpdateHandler = { [weak listener] status in
            switch status {
            case .ready:
                if let port = listener?.port?.rawValue { continuation.yield(.ready(port)) }
                else { continuation.yield(.failure("OAuth listener has no port.")) }
            case .failed: continuation.yield(.failure("Could not start the local Google sign-in callback."))
            default: break
            }
        }
        let queue = DispatchQueue(label: "jarvis.gmail.oauth")
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            receive(connection, buffer: Data(), state: state, continuation: continuation)
        }
        listener.start(queue: queue)
        let timeout = Task {
            try? await Task.sleep(for: .seconds(180))
            if !Task.isCancelled { continuation.yield(.failure("Google sign-in timed out. Try again.")) }
        }
        defer { timeout.cancel(); listener.cancel(); continuation.finish() }
        var redirect = ""
        for await event in pair.stream {
            try Task.checkCancellation()
            switch event {
            case .ready(let port):
                guard redirect.isEmpty else { continue }
                redirect = "http://127.0.0.1:\(port)/oauth2callback"
                var url = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
                let values = ["client_id": clientID, "redirect_uri": redirect, "response_type": "code",
                    "scope": "https://www.googleapis.com/auth/gmail.readonly", "state": state,
                    "code_challenge": challenge, "code_challenge_method": "S256",
                    "access_type": "offline", "prompt": "consent select_account"]
                url.queryItems = values.map { URLQueryItem(name: $0.key, value: $0.value) }
                guard let address = url.url, NSWorkspace.shared.open(address) else {
                    throw WorkspaceFailure("Could not open the Google sign-in page.")
                }
            case .code(let code):
                guard !redirect.isEmpty else { throw WorkspaceFailure("Invalid callback.") }
                return Authorization(code: code, verifier: verifier, redirect: redirect)
            case .failure(let message): throw WorkspaceFailure(message)
            }
        }
        throw CancellationError()
    }

    private static func receive(_ connection: NWConnection, buffer: Data, state: String,
                                continuation: AsyncStream<Event>.Continuation) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, complete, error in
            var bytes = buffer
            if let data { bytes.append(data) }
            guard bytes.count <= 16384, error == nil else { connection.cancel(); return }
            if let request = String(data: bytes, encoding: .utf8), request.contains("\r\n\r\n") {
                let first = request.components(separatedBy: "\r\n").first?.split(separator: " ") ?? []
                var accepted = false
                var result: Event?
                if first.count == 3, first[0] == "GET", first[1].hasPrefix("/oauth2callback?"),
                   let url = URLComponents(string: String(first[1])),
                   let items = url.queryItems,
                   items.filter({ $0.name == "state" }).count == 1,
                   items.first(where: { $0.name == "state" })?.value == state {
                    if let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty {
                        accepted = true
                        result = .code(code)
                    } else if items.contains(where: { $0.name == "error" }) {
                        result = .failure("Google sign-in was denied or cancelled.")
                    }
                }
                let message = accepted ? "Google sign-in received. Return to JARVIS." : "Sign-in was not completed. Return to JARVIS."
                let body = Data(message.utf8)
                let status = accepted ? "200 OK" : "400 Bad Request"
                var response = Data("HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8)
                response.append(body)
                let callbackResult = result
                connection.send(content: response, completion: .contentProcessed { _ in
                    connection.cancel()
                    if let callbackResult { continuation.yield(callbackResult) }
                })
            } else if complete { connection.cancel() }
            else { receive(connection, buffer: bytes, state: state, continuation: continuation) }
        }
    }
}

private enum GmailAPI {
    struct Token: Decodable, Sendable { let access_token: String; let refresh_token: String?; let expires_in: Int }
    struct Profile: Decodable { let emailAddress: String }
    struct IDs: Decodable { struct ID: Decodable { let id: String }; let messages: [ID]? }
    struct Message: Decodable {
        struct Part: Decodable {
            struct Header: Decodable { let name: String; let value: String }
            struct Body: Decodable { let data: String? }
            let mimeType: String?; let headers: [Header]?; let body: Body?; let parts: [Part]?
            func plainText() -> String? {
                if mimeType == "text/plain", let data = body?.data {
                    var base64 = data.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
                    base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
                    if let decoded = Data(base64Encoded: base64), let text = String(data: decoded, encoding: .utf8) { return text }
                }
                return parts?.compactMap { $0.plainText() }.first
            }
            func header(_ name: String) -> String? { headers?.first { $0.name.lowercased() == name }?.value }
        }
        let id: String; let labelIds: [String]?; let snippet: String?; let internalDate: String?; let payload: Part?
    }
    static func request<T: Decodable>(_ request: URLRequest, as type: T.Type) async throws -> T {
        let session = URLSession(configuration: .ephemeral, delegate: GmailNoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw WorkspaceFailure("Invalid Google response.") }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 || http.statusCode == 400 { throw WorkspaceFailure("Google authorization failed. Verify your OAuth settings, or disconnect and reconnect Gmail.") }
            throw WorkspaceFailure("Google rejected the request (HTTP \(http.statusCode)). Check Gmail API access and try again.")
        }
        return try JSONDecoder().decode(type, from: data)
    }
    static func token(_ fields: [String: String]) async throws -> Token {
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"; req.timeoutInterval = 30
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        req.httpBody = Data(fields.map { $0.key + "=" + ($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "") }.joined(separator: "&").utf8)
        return try await request(req, as: Token.self)
    }
    static func get<T: Decodable>(_ path: String, _ token: String, query: [URLQueryItem] = [], as type: T.Type) async throws -> T {
        var url = URLComponents(string: "https://gmail.googleapis.com/gmail/v1/users/me" + path)!
        if !query.isEmpty { url.queryItems = query }
        var req = URLRequest(url: url.url!)
        req.timeoutInterval = 30; req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return try await request(req, as: type)
    }
    static func profile(_ token: String) async throws -> String {
        try await get("/profile", token, as: Profile.self).emailAddress
    }
    static func recent(_ token: String) async throws -> [WorkspaceRow] {
        let list = try await get("/messages", token, query: [
            URLQueryItem(name: "labelIds", value: "INBOX"), URLQueryItem(name: "maxResults", value: "35")], as: IDs.self)
        let ids = (list.messages ?? []).map(\.id).filter { $0.range(of: "^[a-zA-Z0-9_-]+$", options: .regularExpression) != nil }
        var ordered: [(Int, WorkspaceRow)] = []
        for start in stride(from: 0, to: ids.count, by: 5) {
            let end = min(start + 5, ids.count)
            let batch = try await withThrowingTaskGroup(of: (Int, WorkspaceRow).self) { group in
                for index in start..<end {
                    let id = ids[index]
                    group.addTask {
                        let message = try await get("/messages/\(id)", token,
                            query: [URLQueryItem(name: "format", value: "full")], as: Message.self)
                        return (index, row(message))
                    }
                }
                var result: [(Int, WorkspaceRow)] = []
                for try await item in group { result.append(item) }
                return result
            }
            ordered.append(contentsOf: batch)
        }
        return ordered.sorted { $0.0 < $1.0 }.map { $0.1 }
    }
    static func row(_ message: Message) -> WorkspaceRow {
        let from = message.payload?.header("from") ?? "Unknown sender"
        let name = from.components(separatedBy: "<").first?.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\""))) ?? from
        let date = message.internalDate.flatMap(Double.init).map { Date(timeIntervalSince1970: $0 / 1000) }
        let category = message.labelIds?.contains("CATEGORY_PROMOTIONS") == true ? "Promotions" :
            message.labelIds?.contains("CATEGORY_SOCIAL") == true ? "Social" :
            message.labelIds?.contains("CATEGORY_UPDATES") == true ? "Updates" :
            message.labelIds?.contains("CATEGORY_FORUMS") == true ? "Forums" : "Primary"
        let preview = message.snippet ?? ""
        let detail = message.payload?.plainText() ?? preview
        return WorkspaceRow(id: message.id, title: message.payload?.header("subject") ?? "(No subject)",
            subtitle: from, detail: String(detail.prefix(20000)), unread: message.labelIds?.contains("UNREAD") == true,
            sender: name.isEmpty ? from : name, date: date, category: category, preview: preview, important: message.labelIds?.contains("IMPORTANT") == true || message.labelIds?.contains("STARRED") == true)
    }
}

private final class GmailNoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
