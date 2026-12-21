import Foundation
import JARVISCore

enum MailWorkspaceReader {
    private static let script = #"""
    function run() {
        const mail = Application("Mail");
        const cutoff = new Date(Date.now() - 7 * 86400000);
        const inbox = mail.inbox.messages.whose({dateReceived: {_greaterThan: cutoff}})();
        const dated = inbox.map(m => ({m: m, date: m.dateReceived()}));
        dated.sort((a,b) => b.date - a.date);
        return JSON.stringify(dated.slice(0, 25).map((item, index) => {
            const m = item.m;
            let detail = "";
            try { detail = String(m.content()).slice(0, 5000); } catch (_) {}
            return {id: String(m.id()) + "-" + index, title: String(m.subject()).slice(0, 250),
                subtitle: String(m.sender()).slice(0, 200) + " · " + item.date.toLocaleString(),
                detail: detail, unread: !m.readStatus()};
        }));
    }
    """#

    static func recent() async throws -> [WorkspaceRow] {
        let task = Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-l", "JavaScript", "-e", script]
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            try process.run()
            let timer = DispatchWorkItem {
                if process.isRunning { process.terminate() }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: timer)
            defer { timer.cancel() }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0, data.count < 1_000_000 else {
                throw WorkspaceFailure("Mail could not be read. Open Apple Mail, add your email account and allow JARVIS in System Settings → Privacy & Security → Automation.")
            }
            return try JSONDecoder().decode([WorkspaceRow].self, from: data)
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: { task.cancel() }
    }
}

struct PhoneCallConfiguration: Sendable {
    let account: String
    let token: String
    let from: String
    let to: String

    static func fromEnvironment() -> Self? {
        let env = ProcessInfo.processInfo.environment
        guard let account = env["TWILIO_ACCOUNT_SID"], account.range(of: "^AC[0-9a-fA-F]{32}$", options: .regularExpression) != nil,
              let token = env["TWILIO_AUTH_TOKEN"], !token.isEmpty,
              let from = env["JARVIS_CALL_FROM"], let to = env["JARVIS_CALL_TO"],
              [from, to].allSatisfy({ $0.range(of: "^\\+[1-9][0-9]{7,14}$", options: .regularExpression) != nil }),
              from != to else { return nil }
        return .init(account: account, token: token, from: from, to: to)
    }
}

enum PhoneCallService {
    static func call(_ configuration: PhoneCallConfiguration) async throws {
        guard let url = URL(string: "https://api.twilio.com/2010-04-01/Accounts/\(configuration.account)/Calls.json") else {
            throw WorkspaceFailure("Invalid phone configuration.")
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        let credentials = Data("\(configuration.account):\(configuration.token)".utf8).base64EncodedString()
        request.setValue("Basic \(credentials)", forHTTPHeaderField: "Authorization")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let fields = [
            ("To", configuration.to), ("From", configuration.from),
            ("Twiml", "<Response><Say>Hello boss. This is JARVIS. Your phone connection is online.</Say></Response>"),
            ("Timeout", "25")
        ]
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        request.httpBody = Data(fields.map { key, value in
            key + "=" + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        }.joined(separator: "&").utf8)
        let config = URLSessionConfiguration.ephemeral
        let session = URLSession(configuration: config, delegate: CallNoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse, (200...299).contains(response.statusCode),
              let body = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sid = body["sid"] as? String, sid.hasPrefix("CA") else {
            throw WorkspaceFailure("The phone provider did not confirm the call.")
        }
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
