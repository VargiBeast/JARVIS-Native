import SwiftUI
import JARVISServices

struct PhoneCallingPanel: View {
    let workspace: NativeWorkspace
    var credentialsChanged: () -> Void = {}
    @State private var account = ""
    @State private var token = ""
    @State private var from = ""
    @State private var to = ""
    @State private var saved = false
    @State private var editing = false
    @State private var busy = false
    @State private var message = ""
    @State private var failed = false
    @State private var removePrompt = false
    @State private var sms = ""
    @State private var smsPrompt = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Call my phone", systemImage: "phone").font(.headline)
                Spacer()
                Link("Twilio Console", destination: URL(string: "https://console.twilio.com/")!)
                Link("Setup guide", destination: URL(string: "https://github.com/VargiBeast/JARVIS-Native/blob/main/docs/PHONE-CALLING.md")!)
            }
            Text("JARVIS calls your phone. Enable remote communication below for two-way conversation; otherwise it plays a greeting. A Twilio Voice number is required. Calls can cost money.")
                .font(.callout).foregroundStyle(.secondary)
            if editing {
                Text("1. In Twilio Console, copy your live Account SID and Auth Token.").font(.callout)
                TextField("Account SID (AC…)", text: $account)
                SecureField(saved ? "Auth Token · leave blank to keep saved token" : "Auth Token", text: $token)
                Text("2. Enter the Voice number from Active Numbers and your own mobile with country codes. On a trial, verify the mobile in Verified Caller IDs.").font(.callout)
                TextField("From · Twilio number", text: $from)
                TextField("To · your mobile, e.g. +47 followed by 8 digits", text: $to)
                HStack {
                    Button("Save in Keychain") {
                        do {
                            try PhoneCallStore.save(account: account, token: token, from: from, to: to)
                            credentialsChanged()
                            token = ""
                            loadSaved()
                            if saved && !editing { report("Saved. Check the connection before placing a call.") }
                        } catch { report(error.localizedDescription, error: true) }
                    }.buttonStyle(.borderedProminent)
                    if saved { Button("Cancel") { loadSaved() } }
                }
            } else {
                Text("Twilio •••• \(from.suffix(4))  →  Your phone •••• \(to.suffix(4))")
                    .font(.callout.monospacedDigit())
                HStack {
                    Button("Check connection") { run(testCall: false) }.buttonStyle(.borderedProminent)
                    Button("Test call…") { run(testCall: true) }
                    Button("Edit") { editing = true; message = "" }
                    Button("Remove", role: .destructive) { removePrompt = true }
                }
                HStack {
                    TextField("SMS to your approved phone", text: $sms)
                    Button("Send SMS…") { smsPrompt = true }.disabled(sms.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sms.count > 480)
                }
                Text("Check connection verifies your account and sending number without placing a call. Test calls require confirmation.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if busy { ProgressView().controlSize(.small) }
            if !message.isEmpty {
                Text(message).font(.callout).foregroundStyle(failed ? Color.orange : Color.secondary).textSelection(.enabled)
            }
        }
        .textFieldStyle(.roundedBorder)
        .disabled(busy)
        .onAppear { loadSaved() }
        .onDisappear { token = "" }
        .confirmationDialog("Send this message to your approved phone? Carrier charges may apply.", isPresented: $smsPrompt) {
            Button("Send SMS") {
                busy = true
                Task { @MainActor in
                    defer { busy = false }
                    do {
                        guard let c = try PhoneCallStore.saved() else { return }
                        try await PhoneCallService.sendSMS(c, text: sms)
                        sms = ""; report("Twilio accepted the SMS. Delivery is not confirmed.")
                    } catch { report("SMS not confirmed. Check Twilio logs before retrying.", error: true) }
                }
            }
        }
        .confirmationDialog("Remove the saved Twilio details from this Mac?", isPresented: $removePrompt) {
            Button("Remove from Keychain", role: .destructive) {
                do {
                    try PhoneCallStore.remove()
                    credentialsChanged()
                    loadSaved()
                    report("Saved details removed. Launch environment settings, if supplied, still apply.")
                } catch { report(error.localizedDescription, error: true) }
            }
        }
    }

    private func loadSaved() {
        token = ""; message = ""
        do {
            let c = try PhoneCallStore.saved()
            account = c?.account ?? ""; from = c?.from ?? ""; to = c?.to ?? ""
            saved = c != nil; editing = !saved
        } catch { editing = true; report(error.localizedDescription, error: true) }
    }
    private func report(_ text: String, error: Bool = false) {
        message = text; failed = error
    }
    private func run(testCall: Bool) {
        guard !busy else { return }
        busy = true; message = ""
        Task { @MainActor in
            defer { busy = false }
            if testCall {
                let result = await workspace.requestCall()
                report(result.message, error: !result.success)
            } else {
                do {
                    guard let configuration = try PhoneCallStore.saved() else { loadSaved(); return }
                    try await PhoneCallService.checkConnection(configuration)
                    report("Twilio recognized your account and Voice number. No call was placed. Use Test call to check delivery.")
                } catch { report(error.localizedDescription, error: true) }
            }
        }
    }
}
