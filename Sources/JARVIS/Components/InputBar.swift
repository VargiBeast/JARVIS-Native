import AppKit
import SwiftUI
import JARVISCore
import JARVISServices

struct InputBar: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    @EnvironmentObject private var intelligence: ApplicationCore
    @EnvironmentObject private var voice: VoiceCoordinator
    @State private var draft = ""
    @FocusState private var focused: Bool
    private var busy: Bool {
        intelligence.isGenerating || runtime.contextualBusy || runtime.approving || runtime.switchingToTarget
    }
    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !runtime.approving && !runtime.switchingToTarget && !runtime.voiceSubmissionPending
    }

    var body: some View {
        VStack(spacing: 10) {
            if runtime.cameraOpen {
                ChatCameraAttachment(studio: runtime.camera)
            }
            if runtime.screenOpen {
                VStack(alignment: .trailing) {
                    Button("Detach screen", systemImage: "xmark") { runtime.sounds.play(.dismiss); runtime.screenOpen = false }
                        .buttonStyle(.plain).font(.caption)
                    LiveViewPanel().frame(maxHeight: 225)
                }.padding(12).jarvisGlass(cornerRadius: 19, tint: .cyan.opacity(0.18), glowIntensity: 0.6)
            }
            if busy || runtime.continuousVoiceActive || voice.status.phase != .idle || intelligence.emergencyStopped || intelligence.autonomyProgress?.needsApproval == true {
                HStack(spacing: 9) {
                    VoiceStatusChip()
                    if runtime.switchingToTarget || runtime.approving {
                        Text("Switch to target window…").font(.caption).foregroundStyle(.orange)
                    }
                    Spacer()
                    if intelligence.emergencyStopped {
                        Button("Reset stop") { Task { await intelligence.resetEmergencyStop() } }.buttonStyle(.plain).foregroundStyle(.cyan)
                    }
                    if busy || voice.status.phase != .idle || intelligence.autonomyProgress?.needsApproval == true {
                        Button("Stop", systemImage: "stop.fill") { runtime.stopAll() }
                            .buttonStyle(.plain).foregroundStyle(.orange)
                            .keyboardShortcut(".", modifiers: [.command, .shift])
                    }
                }.padding(.horizontal, 8)
            }
            if let error = voice.status.lastError, voice.status.phase == .error || voice.status.usingFallback {
                Label(error, systemImage: voice.status.phase == .error ? "exclamationmark.triangle" : "waveform")
                    .font(.caption).foregroundStyle(voice.status.phase == .error ? Color.orange : Color.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled).padding(.horizontal, 8)
            }
            VStack(alignment: .leading, spacing: 12) {
                if runtime.cameraAttached {
                    Label("Camera attached · questions use the captured frame", systemImage: "camera")
                        .font(.caption).foregroundStyle(.cyan)
                }
                TextField("Ask J.A.R.V.I.S. anything…", text: $draft, axis: .vertical)
                    .textFieldStyle(.plain).font(.system(size: 16)).lineLimit(1...5)
                    .focused($focused).onSubmit(send)
                    .accessibilityLabel("Message J.A.R.V.I.S.")
                HStack(spacing: 12) {
                    Menu {
                        Button(runtime.cameraOpen ? "Detach camera" : "Attach camera", systemImage: "camera") {
                            runtime.sounds.play(.navigate)
                            if runtime.cameraOpen { runtime.detachCamera() } else { runtime.cameraOpen = true }
                        }
                        Button(runtime.screenOpen ? "Detach screen" : "Share screen", systemImage: "display") { runtime.sounds.play(.navigate); runtime.screenOpen.toggle() }
                        Divider()
                        Button("Inbox", systemImage: "envelope") { runtime.submit("Open inbox") }
                        Button("Calendar", systemImage: "calendar") { runtime.submit("Open calendar") }
                        Button("Weather", systemImage: "cloud.sun") { runtime.submit("What's the weather?") }
                        Button("Now playing", systemImage: "music.note") { runtime.submit("What's playing?") }
                        Divider()
                        Button("Call my phone", systemImage: "phone") { runtime.submit("Call my phone") }
                    } label: { Image(systemName: "plus.circle").font(.system(size: 20, weight: .light)).frame(width: 27, height: 30) }
                        .menuStyle(.borderlessButton).fixedSize().help("Attach or request a tool")
                    Menu {
                        Toggle("Enable computer control", isOn: Binding(get: { intelligence.computerControlEnabledPreference },
                                                                          set: { runtime.sounds.play(.click); intelligence.setComputerControlEnabled($0) }))
                        Toggle("Preview only", isOn: $runtime.computerPreview).disabled(!intelligence.computerControlEnabledPreference)
                            .onChange(of: runtime.computerPreview) { _, _ in runtime.sounds.play(.click) }
                        Text("Computer requests use the conversation. Sensitive actions need approval.")
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "cursorarrow.rays").font(.system(size: 13))
                            Text(!intelligence.computerControlEnabledPreference || runtime.computerPreview ? "Preview" : "Control enabled").font(.caption)
                        }.foregroundStyle(!intelligence.computerControlEnabledPreference || runtime.computerPreview ? Color.secondary : .cyan)
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(.white.opacity(0.065), in: Capsule())
                    }.menuStyle(.borderlessButton).fixedSize().help("Computer action permissions")
                    Spacer()
                    Button {
                        runtime.toggleContinuousVoice()
                    } label: {
                        Label(runtime.continuousVoiceActive ? "End continuous" : "Continuous talk",
                              systemImage: runtime.continuousVoiceActive ? "stop.circle.fill" : "waveform.circle")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(runtime.continuousVoiceActive ? Color.orange : Color.cyan)
                            .padding(.horizontal, 9).padding(.vertical, 7)
                            .background((runtime.continuousVoiceActive ? Color.orange : Color.cyan).opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(runtime.continuousVoiceActive ? "End hands-free listening" : "Start hands-free conversation; JARVIS listens again after each reply")
                    Button { runtime.pressVoiceButton() } label: {
                        Image(systemName: runtime.continuousVoiceActive ? "stop.fill" : voice.status.phase == .listening ? "waveform" : "mic")
                            .font(.system(size: 18)).foregroundStyle(runtime.continuousVoiceActive ? Color.orange : Color.cyan)
                            .frame(width: 35, height: 36)
                    }.buttonStyle(.plain)
                        .disabled(!runtime.continuousVoiceActive && (voice.status.phase == .transcribing || voice.status.phase == .requestingMicrophone))
                        .help(runtime.continuousVoiceActive ? "End continuous conversation" : voice.status.phase == .listening ? "Finish listening" : "Start voice conversation")
                    Button(action: send) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(canSend ? Color.white : Color.white.opacity(0.45))
                            .frame(width: 38, height: 38)
                            .background(canSend ? Color(red: 0.13, green: 0.44, blue: 0.77) : .white.opacity(0.08), in: Circle())
                            .overlay(Circle().stroke(.white.opacity(0.16)))
                    }.buttonStyle(.plain).disabled(!canSend).help("Send message").accessibilityLabel("Send message")
                }
            }.padding(.horizontal, 17).padding(.vertical, 13)
                .jarvisGlass(cornerRadius: 25, tint: .cyan.opacity(0.28), glowIntensity: 0.72)
            HStack {
                Text(runtime.wakeStatus).lineLimit(1)
                Spacer()
                if runtime.cameraAttached { Text(runtime.cameraCloudConsent ? "Camera cloud consent active" : "Camera context is private") }
                else { Text(intelligence.configuration.usesGemini ? "Chat uses Gemini" : "Local model") }
            }.font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 5)
        }
        .onAppear { focused = true }
        .onChange(of: intelligence.activeConversationID) { _, _ in draft = "" }
    }
    private func send() {
        guard canSend else { return }
        let text = draft
        draft = ""
        runtime.submit(text)
        focused = true
    }
}

private struct ChatCameraAttachment: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    @EnvironmentObject private var core: ApplicationCore
    @ObservedObject var studio: CameraStudio
    @State private var device = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(studio.phase.rawValue, systemImage: "camera").font(.headline)
                Spacer()
                Button("Detach", systemImage: "xmark") { runtime.sounds.play(.dismiss); runtime.detachCamera() }.buttonStyle(.plain)
            }
            HStack(spacing: 10) {
                ChatCameraFrame(preview: studio.livePreview, still: studio.still, live: studio.showingLive)
                    .frame(width: 156, height: 100).clipShape(RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Camera", selection: $device) {
                        ForEach(studio.devices) { camera in Text(camera.name).tag(camera.id) }
                    }.labelsHidden()
                    HStack {
                        if studio.phase == .live {
                            Button("Capture") { runtime.sounds.play(.click); studio.capture(); runtime.cameraAttached = true }.disabled(studio.busy)
                            Button("Pause") { runtime.sounds.play(.click); studio.pause() }
                        } else {
                            Button("Start") { runtime.sounds.play(.click); studio.start(device) }.disabled(device.isEmpty || studio.phase == .starting)
                            Button("Refresh") { Task { await refresh() } }
                        }
                    }
                    Toggle("Use camera in next message", isOn: $runtime.cameraAttached)
                        .disabled(studio.still == nil && studio.phase != .live)
                    if core.configuration.usesGemini {
                        Toggle("Allow sending captured frames to Gemini for this session", isOn: $runtime.cameraCloudConsent)
                            .font(.caption)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if let problem = studio.problem { Text(problem).font(.caption).foregroundStyle(.orange) }
            if studio.busy { ProgressView().controlSize(.small) }
        }.padding(13).jarvisGlass(cornerRadius: 20, tint: .cyan.opacity(0.20), glowIntensity: 0.58)
        .task { await refresh() }
        .onDisappear { if runtime.cameraOpen { runtime.detachCamera() } }
    }
    private func refresh() async {
        await studio.refresh()
        if !studio.devices.contains(where: { $0.id == device }) { device = studio.devices.first?.id ?? "" }
    }
}

private struct ChatCameraFrame: View {
    @ObservedObject var preview: CameraPreview
    let still: Data?
    let live: Bool
    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
            if let data = live ? preview.frame : still, let image = NSImage(data: data) {
                Image(nsImage: image).resizable().scaledToFit()
            } else { Image(systemName: "camera.aperture").font(.largeTitle).foregroundStyle(.secondary) }
        }
    }
}
