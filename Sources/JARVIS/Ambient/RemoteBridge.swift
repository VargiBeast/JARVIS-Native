import Foundation
import Security
import SwiftUI
import JARVISCore
import JARVISServices

private enum RemotePIN {
    static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.jarvis.native.remote", kSecAttrAccount as String: "voice-pin"]
    }
    static func load() -> String? {
        var args = query
        args[kSecReturnData as String] = true
        args[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(args as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func save(_ pin: String) throws {
        let value: [String: Any] = [kSecValueData as String: Data(pin.utf8)]
        var status = SecItemUpdate(query as CFDictionary, value as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query.merging(value) { _, new in new } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw WorkspaceFailure("Could not save the remote PIN in Keychain.") }
    }
}

@MainActor
final class RemoteBridge: ObservableObject {
    @Published private(set) var status = "Stopped"
    @Published private(set) var online = false
    @Published var origin = UserDefaults.standard.string(forKey: "jarvis.remote.origin") ?? ""
    @Published var python = UserDefaults.standard.string(forKey: "jarvis.remote.python") ?? "/usr/bin/python3"
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey: "jarvis.remote.enabled")
    private var process: Process?
    private var input: Pipe?
    private var monitor: Task<Void, Never>?
    private var nonce = ""
    private var activeOrigin: String?
    private var generation = UUID()
    var voiceURL: URL? {
        guard online, let activeOrigin else { return nil }
        return URL(string: activeOrigin + "/voice/out")
    }
    func restore() {
        if enabled { start() }
    }
    func configure(pin: String) throws {
        let value = origin.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: value), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.port == nil, url.query == nil,
              url.fragment == nil, url.path.isEmpty else { throw WorkspaceFailure("Enter the HTTPS tunnel origin, without a path or port.") }
        guard python.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: python) else {
            throw WorkspaceFailure("Select an installed, trusted Python 3 executable.")
        }
        if !pin.isEmpty {
            guard (6...8).contains(pin.count), pin.allSatisfy({ $0.isASCII && $0.isNumber }) else {
                throw WorkspaceFailure("Choose a 6–8 digit voice PIN.")
            }
            try RemotePIN.save(pin)
        }
        guard RemotePIN.load() != nil else { throw WorkspaceFailure("Set a voice PIN.") }
        origin = value
        UserDefaults.standard.set(origin, forKey: "jarvis.remote.origin")
        UserDefaults.standard.set(python, forKey: "jarvis.remote.python")
        enabled = true; UserDefaults.standard.set(true, forKey: "jarvis.remote.enabled")
        start()
    }
    func disable() {
        enabled = false; UserDefaults.standard.set(false, forKey: "jarvis.remote.enabled")
        stop()
    }
    func stop() {
        generation = UUID()
        monitor?.cancel(); monitor = nil
        try? input?.fileHandleForWriting.close(); input = nil
        if let process, process.isRunning { process.terminate() }
        process = nil; online = false; activeOrigin = nil; status = "Stopped"
    }
    func start() {
        stop()
        do {
            guard let phone = try PhoneCallStore.saved(), let pin = RemotePIN.load() else {
                throw WorkspaceFailure("Save Twilio credentials and a voice PIN first.")
            }
            guard let helper = Bundle.main.url(forResource: "remote-bridge", withExtension: "py") else {
                throw WorkspaceFailure("Remote helper is available in the packaged Mac app.")
            }
            let local = NativePreferenceStore().localConfiguration
            nonce = UUID().uuidString + UUID().uuidString
            let config = try PhoneCallService.remoteConfiguration(phone, origin: origin, pin: pin, host: local.host, model: local.model, health: nonce)
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: python)
            p.arguments = ["-I", "-u", helper.path]
            p.standardInput = pipe; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try p.run(); process = p; input = pipe
            try pipe.fileHandleForWriting.write(contentsOf: config + Data([10]))
            activeOrigin = origin; status = "Starting local bridge…"
            let token = generation
            monitor = Task { [weak self] in
                while !Task.isCancelled, let self, self.generation == token {
                    guard p.isRunning else { self.online = false; self.status = "Bridge exited. Check Python, local model, PIN and port 8765."; return }
                    var request = URLRequest(url: URL(string: "http://127.0.0.1:8765/health")!)
                    request.setValue("Bearer " + self.nonce, forHTTPHeaderField: "Authorization")
                    request.timeoutInterval = 2
                    let response = try? await URLSession.shared.data(for: request)
                    guard self.generation == token, !Task.isCancelled else { return }
                    if let (data, response) = response, (response as? HTTPURLResponse)?.statusCode == 200 {
                        self.online = true; self.status = "Local bridge ready · " + String(decoding: data, as: UTF8.self)
                    } else { self.online = false; self.status = "Waiting for local bridge. Check port 8765." }
                    try? await Task.sleep(for: .seconds(3))
                }
            }
        } catch { stop(); status = error.localizedDescription }
    }
}

struct RemoteBridgePanel: View {
    @ObservedObject var bridge: RemoteBridge
    @State private var pin = ""
    @State private var issue = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Remote calls & SMS", systemImage: "phone.and.waveform").font(.headline)
            Text("Approved owner number only. Voice requires a PIN. Twilio transcribes speech and plays replies from local Ollama. Remote chat cannot run desktop actions or access private records. Carrier charges may apply.").font(.caption)
            TextField("HTTPS tunnel origin", text: $bridge.origin)
            TextField("Trusted Python 3 path", text: $bridge.python)
            SecureField("Voice PIN (6–8 digits; blank keeps saved)", text: $pin)
            Text("Tunnel → http://127.0.0.1:8765").font(.caption.monospaced())
            if !bridge.origin.isEmpty {
                Text("Voice POST: " + bridge.origin + "/voice/in\nSMS POST: " + bridge.origin + "/sms").font(.caption).textSelection(.enabled)
            }
            HStack {
                Button("Save & start") {
                    do { try bridge.configure(pin: pin); pin = ""; issue = "" }
                    catch { issue = error.localizedDescription }
                }.buttonStyle(.borderedProminent)
                Button("Disable") { bridge.disable() }
                Link("Webhook setup", destination: URL(string: "https://github.com/VargiBeast/JARVIS-Native/blob/main/docs/REMOTE-COMMUNICATION.md")!)
            }
            Label(bridge.status, systemImage: bridge.online ? "checkmark.circle" : "circle.dashed").font(.caption).foregroundStyle(bridge.online ? Color.green : Color.secondary)
            if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.orange) }
            Text("Local readiness does not confirm Twilio or tunnel reachability. A signed incoming request updates the status.").font(.caption).foregroundStyle(.secondary)
        }.textFieldStyle(.roundedBorder)
    }
}
