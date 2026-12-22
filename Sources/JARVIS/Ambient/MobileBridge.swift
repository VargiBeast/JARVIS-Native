import AppKit
import Foundation
import Security
import SwiftUI
import JARVISCore
import JARVISServices

/// Independent private phone web endpoint. The bearer key never appears in
/// the URL, process arguments, UserDefaults, or a diagnostic message.
@MainActor
final class MobileBridge: ObservableObject {
    @Published var origin = UserDefaults.standard.string(forKey: "jarvis.mobile.origin") ?? ""
    @Published var python = UserDefaults.standard.string(forKey: "jarvis.mobile.python") ?? "/usr/bin/python3"
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey: "jarvis.mobile.enabled")
    @Published private(set) var status = "Stopped"
    @Published private(set) var online = false
    @Published private(set) var access: String?
    private var process: Process?
    private var input: Pipe?
    private var monitor: Task<Void, Never>?
    private var generation = UUID()

    private var keyQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.jarvis.native.mobile", kSecAttrAccount as String: "access"]
    }
    private func loadKey() -> String? {
        var q = keyQuery
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    private func newKey() throws -> String {
        let key = UUID().uuidString + UUID().uuidString
        let data: [String: Any] = [kSecValueData as String: Data(key.utf8)]
        var result = SecItemUpdate(keyQuery as CFDictionary, data as CFDictionary)
        if result == errSecItemNotFound {
            result = SecItemAdd(keyQuery.merging(data) { _, new in new } as CFDictionary, nil)
        }
        guard result == errSecSuccess else { throw WorkspaceFailure("Could not save the mobile access key in Keychain.") }
        return key
    }
    private func validatedOrigin() throws -> String {
        let value = origin.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        guard let u = URL(string: value), u.scheme == "https",
              let host = u.host, host.hasSuffix(".ts.net"), value == "https://" + host,
              u.user == nil, u.password == nil, u.port == nil,
              u.query == nil, u.fragment == nil, u.path.isEmpty else {
            throw WorkspaceFailure("Enter the private Tailscale Serve HTTPS address ending in .ts.net, without a path.")
        }
        return value
    }
    func configure(rotate: Bool = false) throws {
        let value = try validatedOrigin()
        guard python.hasPrefix("/"), FileManager.default.isExecutableFile(atPath: python) else {
            throw WorkspaceFailure("Select an installed, trusted Python 3 executable.")
        }
        if rotate || loadKey() == nil { _ = try newKey() }
        origin = value
        UserDefaults.standard.set(value, forKey: "jarvis.mobile.origin")
        UserDefaults.standard.set(python, forKey: "jarvis.mobile.python")
        enabled = true; UserDefaults.standard.set(true, forKey: "jarvis.mobile.enabled")
        start()
    }

    func restore() { if enabled { start() } }
    func disable() {
        enabled = false; UserDefaults.standard.set(false, forKey: "jarvis.mobile.enabled")
        stop()
    }
    func stop() {
        generation = UUID()
        monitor?.cancel(); monitor = nil
        try? input?.fileHandleForWriting.close(); input = nil
        if let process, process.isRunning { process.terminate() }
        process = nil; access = nil; online = false; status = "Stopped"
    }
    private func start() {
        stop()
        do {
            let url = try validatedOrigin()
            guard let key = loadKey(), let helper = Bundle.main.url(forResource: "remote-bridge", withExtension: "py") else {
                throw WorkspaceFailure("Save the mobile access key and use the packaged app.")
            }
            let local = NativePreferenceStore().localConfiguration
            let health = UUID().uuidString + UUID().uuidString
            let config = try JSONEncoder().encode(["mode":"mobile","public":url,"access":key,
                                                   "ollama":local.host,"model":local.model,"health":health])
            let p = Process(), pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: python)
            p.arguments = ["-I", "-u", helper.path]
            p.standardInput = pipe
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
            try p.run(); process = p; input = pipe
            try pipe.fileHandleForWriting.write(contentsOf: config + Data([10]))
            access = key; status = "Starting private phone server…"
            let token = generation
            monitor = Task { [weak self] in
                while !Task.isCancelled, let self, self.generation == token {
                    guard p.isRunning else {
                        self.online = false; self.status = "Server exited. Check Python, local model and port 8766."; return
                    }
                    var request = URLRequest(url: URL(string: "http://127.0.0.1:8766/health")!)
                    request.setValue("Bearer " + health, forHTTPHeaderField: "Authorization")
                    request.timeoutInterval = 2
                    let response = try? await URLSession.shared.data(for: request)
                    guard self.generation == token, !Task.isCancelled else { return }
                    if let (data, response) = response, (response as? HTTPURLResponse)?.statusCode == 200 {
                        self.online = true; self.status = "Local server ready · " + String(decoding: data, as: UTF8.self)
                    } else { self.online = false; self.status = "Waiting for local port 8766." }
                    try? await Task.sleep(for: .seconds(3))
                }
            }
        } catch { stop(); status = error.localizedDescription }
    }
}

struct MobileBridgePanel: View {
    @ObservedObject var bridge: MobileBridge
    @State private var issue = ""
    @State private var reveal = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Private phone — no Twilio fees", systemImage: "iphone.and.arrow.forward").font(.headline)
            Text("Use your iPhone browser over Tailscale to type or dictate a message and play JARVIS's response. Your Mac stays awake and runs local Ollama. No cellular phone number, SMS billing or incoming phone ringing.").font(.caption)
            TextField("Tailscale HTTPS address (.ts.net)", text: $bridge.origin)
            TextField("Trusted Python 3 path", text: $bridge.python)
            Text("tailscale serve --bg 8766").font(.caption.monospaced()).textSelection(.enabled)
            Text("Use Serve, not Funnel. Do not expose this port publicly.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Button("Save & start") {
                    do { try bridge.configure(); issue = "" }
                    catch { issue = error.localizedDescription }
                }.buttonStyle(.borderedProminent)
                Button("Stop") { bridge.disable(); reveal = false }
                Link("Setup instructions", destination: URL(string: "https://github.com/VargiBeast/JARVIS-Native/blob/main/docs/PRIVATE-PHONE.md")!)
            }
            if let access = bridge.access {
                HStack {
                    Button(reveal ? "Hide key" : "Reveal key") { reveal.toggle() }
                    Button("Copy access key") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(access, forType: .string)
                    }
                    Button("Rotate key") {
                        do { try bridge.configure(rotate: true); reveal = false; issue = "" }
                        catch { issue = error.localizedDescription }
                    }
                }
                if reveal { Text(access).font(.caption.monospaced()).textSelection(.enabled) }
            }
            Label(bridge.status, systemImage: bridge.online ? "checkmark.circle" : "circle.dashed")
                .font(.caption).foregroundStyle(bridge.online ? Color.green : Color.secondary)
            if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.orange) }
            Text("Local status does not confirm iPhone reachability. Access keys grant private AI chat only; no desktop tools or personal records.").font(.caption).foregroundStyle(.secondary)
        }.textFieldStyle(.roundedBorder)
    }
}
