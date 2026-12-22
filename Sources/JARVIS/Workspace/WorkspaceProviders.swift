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
