import SwiftUI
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
                    Button("Call me…") { runCall() }.disabled(!bridge.registered || !bridge.voiceReady || bridge.inCall)
                    if bridge.inCall { Button("Hang up") { runCommand("hangup") } }
                }
            }
            Label(bridge.status,systemImage:bridge.registered ? "checkmark.circle.fill" : "circle.dashed")
                .font(.caption).foregroundStyle(bridge.registered ? Color.green : Color.secondary)
            if bridge.registered && !bridge.voiceReady {
                Text("Messaging is connected. Configure the local Whisper CLI and model in Voice settings for calls, then reconnect.").font(.caption).foregroundStyle(.orange)
            }
            if !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.orange).textSelection(.enabled) }
            Text("Registration confirms a SIP connection, not phone delivery. The phone sends PIN followed by your secret PIN to authorize messages for one hour. Remote requests use local Ollama only, with no desktop tools or private records.").font(.caption).foregroundStyle(.secondary)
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
