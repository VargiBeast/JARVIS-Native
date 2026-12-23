import SwiftUI
import AppKit
import JARVISServices

struct PhoneCallingPanel: View {
    let workspace: NativeWorkspace
    @ObservedObject var bridge: SIPPhoneBridge
    @State private var account=""
    @State private var owner=""
    @State private var password=""
    @State private var pin=""
    @State private var draft=""
    @State private var issue=""
    @State private var editing=true
    @State private var saved=false
    @State private var busy=false
    @State private var confirmMessage=false
    @State private var confirmRemove=false
    @State private var showDiagnostics=true

    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Label("Free internet calls & messages",systemImage:"phone.and.waveform").font(.headline)
            Text("Create two free Linphone SIP accounts: JARVIS on your Mac, and you on the iPhone app. No Twilio, public tunnel, cellular number or per-message fees. The Mac must be awake; calls use turns and a keypad PIN.").font(.caption)
            HStack {
                Link("Create account",destination:URL(string:"https://subscribe.linphone.org/register/email")!)
                Link("iPhone app",destination:URL(string:"https://apps.apple.com/no/app/linphone/id360065638")!)
                Link("Setup guide",destination:URL(string:"https://github.com/VargiBeast/JARVIS-Native/blob/main/docs/PHONE-CALLING.md")!)
            }
            if editing {
                TextField("JARVIS Linphone username",text:$account)
                TextField("Your approved Linphone username",text:$owner)
                SecureField(saved ? "Password (blank keeps same account)" : "JARVIS account password",text:$password)
                SecureField(saved ? "PIN (blank keeps saved)" : "6–8 digit keypad PIN",text:$pin)
                TextField("SIP Python executable",text:$bridge.python)
                Button("Save & connect") {
                    do {
                        bridge.disable()
                        try PhoneCallStore.save(account:account,owner:owner,password:password,pin:pin)
                        password=""; pin=""; load()
                        try bridge.configure()
                        issue=""
                    } catch { issue=error.localizedDescription }
                }.buttonStyle(.borderedProminent)
            } else {
                Text("sip:"+account+"@sip.linphone.org  →  "+owner).font(.caption.monospaced())
                HStack {
                    Button(bridge.enabled ? "Reconnect" : "Connect") {
                        do { try bridge.configure(); issue="" }
                        catch { issue=error.localizedDescription }
                    }.buttonStyle(.borderedProminent)
                    Button("Stop") { bridge.disable() }
                    Button("Edit") { editing=true }
                    Button("Remove",role:.destructive) { confirmRemove=true }
                }
                HStack {
                    TextField("Message to your phone",text:$draft)
                    Button("Send…") { confirmMessage=true }
                        .disabled(!bridge.registered || draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || draft.count>480)
                }
                HStack {
                    Button(bridge.voiceReady ? "Call me…" : "Test call…") { runCall() }.disabled(!bridge.registered || bridge.inCall)
                    if bridge.inCall { Button("Hang up") { runCommand("hangup") } }
                }
            }
            Label(bridge.status,systemImage:bridge.registered ? "checkmark.circle.fill" : "circle.dashed")
                .font(.caption).foregroundStyle(bridge.registered ? Color.green : Color.secondary)
            diagnostics
            if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.orange).textSelection(.enabled) }
            Text("Registration is not delivery. Send PIN followed by your private PIN in a basic SIP chat, wait for confirmation, then send a message. Remote replies use local Ollama only. Diagnostic calls can connect even before Whisper is ready; full conversation requires local speech recognition.").font(.caption).foregroundStyle(.secondary)
        }.textFieldStyle(.roundedBorder).disabled(busy)
            .onAppear { load() }
            .onDisappear { password=""; pin="" }
            .confirmationDialog("Send the message to your approved Linphone account?",isPresented:$confirmMessage) {
                Button("Send") { runCommand("message",text:draft) }
            }
            .confirmationDialog("Remove the saved SIP account from this Mac?",isPresented:$confirmRemove) {
                Button("Remove",role:.destructive) {
                    bridge.disable()
                    do { try PhoneCallStore.remove(); load() }
                    catch { issue=error.localizedDescription }
                }
            }
    }
    private var diagnostics: some View {
            DisclosureGroup("Phone connection diagnostics", isExpanded:$showDiagnostics) {
                VStack(alignment:.leading,spacing:5) {
                    Label(bridge.voiceReady ? "Whisper executable and model found" : "Whisper missing — install local speech recognition",systemImage:bridge.voiceReady ? "checkmark.circle" : "exclamationmark.triangle")
                        .foregroundStyle(bridge.voiceReady ? Color.green : Color.orange)
                    Text("AI · "+bridge.aiStatus)
                    Text("Incoming · "+bridge.messageStatus)
                    Text("Outgoing · "+bridge.deliveryStatus)
                    Text("Call · "+bridge.callStatus)
                    Text("Audio · "+bridge.audioStatus)
                    Text("Test in Linphone while the iPhone app is open. Use a basic one-to-one SIP chat and SRTP audio (not ZRTP). Enter your PIN on the call keypad.")
                        .foregroundStyle(.secondary)
                    if !bridge.voiceReady {
                        Button("Copy free Whisper setup command",systemImage:"doc.on.doc") {
                            let helper=Bundle.main.url(forResource:"setup-phone-voice",withExtension:"sh")?.path ?? "/Applications/JARVIS.app/Contents/Resources/setup-phone-voice.sh"
                            let quoted="'"+helper.replacingOccurrences(of:"'",with:"'\\''")+"'"
                            NSPasteboard.general.clearContents(); NSPasteboard.general.setString("bash "+quoted,forType:.string)
                            issue="Paste the copied command into Terminal. It installs Whisper if needed and downloads a verified multilingual speech model (~148 MB). Then reconnect."
                        }.buttonStyle(.bordered)
                    }
                }.font(.caption).textSelection(.enabled)
            }
    }
    private func load() {
        do {
            let c=try PhoneCallStore.saved()
            account=c?.account ?? ""; owner=c?.owner ?? ""
            saved=c != nil; editing = !saved; password=""; pin=""
        } catch { editing=true; issue=error.localizedDescription }
    }
    private func runCall() {
        busy=true
        Task { @MainActor in
            let result=await workspace.requestCall()
            busy=false; issue=result.message
        }
    }
    private func runCommand(_ name:String,text:String="") {
        busy=true
        Task { @MainActor in
            defer { busy=false }
            do { issue=try await bridge.command(name,text:text); if name=="message" { draft="" } }
            catch { issue=error.localizedDescription }
        }
    }
}
