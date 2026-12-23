import Foundation
import SwiftUI
import JARVISCore
import JARVISServices

@MainActor
final class SIPPhoneBridge: ObservableObject {
    @Published var python = UserDefaults.standard.string(forKey:"jarvis.sip.python") ??
        "~/.local/share/jarvis-sip/venv/bin/python"
    @Published private(set) var enabled = UserDefaults.standard.bool(forKey:"jarvis.sip.enabled")
    @Published private(set) var registered = false
    @Published private(set) var voiceReady = false
    @Published private(set) var inCall = false
    @Published private(set) var status = "Not connected"
    @Published private(set) var messageStatus = "No incoming messages"
    @Published private(set) var deliveryStatus = "No outgoing messages"
    @Published private(set) var callStatus = "No call"
    @Published private(set) var audioStatus = "No audio stream"
    @Published private(set) var aiStatus = "Not checked"
    private var controlPort = 0
    private var process: Process?
    private var input: Pipe?
    private var monitor: Task<Void,Never>?
    private var generation=UUID()
    private var key=""
    private struct Health: Decodable {
        let registered: Bool
        let voiceReady: Bool
        let status: String
        let inCall: Bool
        let messageStatus: String
        let deliveryStatus: String
        let callStatus: String
        let audioStatus: String
        let aiStatus: String
    }
    private struct Reply: Decodable { let message: String }

    func restore() { if enabled { start() } }
    func configure() throws {
        let path=(python as NSString).expandingTildeInPath
        guard path.hasPrefix("/"), FileManager.default.isExecutableFile(atPath:path) else {
            throw PhoneCallError("Run the free phone setup script, then select its Python executable.")
        }
        guard try PhoneCallStore.saved() != nil else { throw PhoneCallError("Save the Linphone accounts first.") }
        UserDefaults.standard.set(python,forKey:"jarvis.sip.python")
        enabled=true; UserDefaults.standard.set(true,forKey:"jarvis.sip.enabled")
        start()
    }
    func disable() {
        enabled=false; UserDefaults.standard.set(false,forKey:"jarvis.sip.enabled")
        stop()
    }
    func stop() {
        generation=UUID(); monitor?.cancel(); monitor=nil
        try? input?.fileHandleForWriting.close(); input=nil
        if let process,process.isRunning { process.terminate() }
        process=nil; registered=false; voiceReady=false; inCall=false; status="Not connected"; key=""; controlPort=0
        messageStatus="No incoming messages"; deliveryStatus="No outgoing messages"; callStatus="No call"; audioStatus="No audio stream"; aiStatus="Not checked"
    }
    private func start() {
        stop()
        do {
            guard let c=try PhoneCallStore.saved(),
                  let helper=Bundle.main.url(forResource:"sip_bridge",withExtension:"py") else {
                throw PhoneCallError("Save your Linphone accounts and use the packaged JARVIS app.")
            }
            let local=NativePreferenceStore().localConfiguration
            let voice=NativePreferenceStore().loadVoice()
            key=UUID().uuidString+UUID().uuidString
            controlPort=Int.random(in: 49152...65535)
            let config=try JSONEncoder().encode(["user":c.account,"owner":c.owner,"password":c.password,"pin":c.pin,
                                                  "health":key,"ollama":local.host,"model":local.model,"control_port":String(controlPort),
                                                  "whisper":(voice.whisperCLIPath as NSString).expandingTildeInPath,
                                                  "whisper_model":(voice.whisperModelPath as NSString).expandingTildeInPath,
                                                  "language":voice.whisperLanguage])
            let p=Process(), channel=Pipe()
            p.executableURL=URL(fileURLWithPath:(python as NSString).expandingTildeInPath)
            p.arguments=["-I","-u",helper.path]
            p.standardInput=channel; p.standardOutput=FileHandle.nullDevice; p.standardError=FileHandle.nullDevice
            try p.run(); process=p; input=channel
            try channel.fileHandleForWriting.write(contentsOf:config+Data([10]))
            status="Connecting to Linphone…"
            let token=generation
            monitor=Task { [weak self] in
                while !Task.isCancelled, let self, self.generation==token {
                    guard p.isRunning else { self.registered=false; self.voiceReady=false; self.inCall=false; self.status="SIP helper exited. Check setup, Python/PJSIP and account settings."; return }
                    var request=URLRequest(url:URL(string:"http://127.0.0.1:\(self.controlPort)/health")!)
                    request.setValue("Bearer "+self.key,forHTTPHeaderField:"Authorization")
                    request.timeoutInterval=2
                    let result=try? await URLSession.shared.data(for:request)
                    guard self.generation==token, !Task.isCancelled else { return }
                    if let (data,response)=result, (response as? HTTPURLResponse)?.statusCode==200,
                       let h=try? JSONDecoder().decode(Health.self,from:data) {
                        self.registered=h.registered; self.voiceReady=h.voiceReady; self.inCall=h.inCall; self.status=h.status
                        self.messageStatus=h.messageStatus; self.deliveryStatus=h.deliveryStatus; self.callStatus=h.callStatus; self.audioStatus=h.audioStatus; self.aiStatus=h.aiStatus
                    } else { self.registered=false; self.voiceReady=false; self.inCall=false; self.status="Waiting for SIP helper…" }
                    try? await Task.sleep(for:.seconds(2))
                }
            }
        } catch { stop(); status=error.localizedDescription }
    }
    func command(_ name: String, text: String = "") async throws -> String {
        guard ["call","message","hangup"].contains(name), registered || name=="hangup", !key.isEmpty else {
            throw PhoneCallError("Connect your Linphone account first.")
        }
        let token=generation
        var request=URLRequest(url:URL(string:"http://127.0.0.1:\(controlPort)/"+name)!)
        request.httpMethod="POST"; request.timeoutInterval=6
        request.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        request.httpBody=try JSONEncoder().encode(["text":text])
        let (data,response)=try await URLSession.shared.data(for:request)
        guard token==generation else { throw PhoneCallError("Connection changed; command not confirmed.") }
        let msg=(try? JSONDecoder().decode(Reply.self,from:data).message) ?? "SIP command not confirmed."
        guard (response as? HTTPURLResponse)?.statusCode==200 else { throw PhoneCallError(msg) }
        return msg
    }
}
