import SwiftUI
import UniformTypeIdentifiers
import JARVISCore
import JARVISServices

struct CameraView: View {
    @EnvironmentObject private var core: ApplicationCore
    @EnvironmentObject private var sharedVoice: VoiceCoordinator
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var studio = CameraStudio()
    // Never publish these transcripts to the normal chat or automation path.
    @StateObject private var voice = VoiceCoordinator(broadcastTranscripts: false)
    @State private var device = ""
    @State private var draft = ""
    @State private var remote = false
    @State private var note: CameraTurn?
    @State private var notice = ""
    @State private var voiceTask: Task<Void, Never>?

    private var running: Bool { studio.phase == .live || studio.phase == .starting }
    private var canAsk: Bool {
        !studio.busy && studio.phase != .starting && (studio.still != nil || studio.phase == .live)
    }

    var body: some View {
        VStack(spacing: 12) {
            controls
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 10) {
                    sourceBar
                    ZStack {
                        RoundedRectangle(cornerRadius: 14).fill(.black.opacity(0.68))
                        if studio.showingLive {
                            CameraFeed(preview: studio.livePreview)
                        } else if let data = studio.still {
                            picture(data)
                        } else {
                            ContentUnavailableView("Camera \(studio.phase.rawValue.lowercased())",
                                systemImage: "camera.aperture",
                                description: Text("Start the camera to preview. Ask a question to freeze one frame."))
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if studio.phase == .live && !studio.showingLive {
                            CameraFeed(preview: studio.livePreview)
                                .frame(width: 124, height: 80)
                                .background(.black)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .overlay(alignment: .topLeading) {
                                    Text("LIVE").font(.caption2.bold()).padding(3).background(.black.opacity(0.7))
                                }.padding(10)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(.cyan.opacity(0.35)))
                    HStack {
                        Button("Capture still", systemImage: "camera") { studio.capture() }
                            .disabled(studio.phase != .live || studio.busy)
                        Button("Read text") { ask("Read text", intent: .ocr) }.disabled(!canAsk)
                        Menu("Draw") {
                            ForEach(DrawingStyle.allCases, id: \.rawValue) { style in
                                Button(style.rawValue) { ask("Draw this as a \(style.rawValue)", intent: .draw) }
                            }
                            Button("Object only") { ask("Draw only the object without the background") }
                        }.disabled(!canAsk).fixedSize()
                    }
                }
                results.frame(minWidth: 250, idealWidth: 315, maxWidth: 370)
            }
            if let issue = studio.problem ?? voice.status.lastError {
                Text(issue).foregroundStyle(.orange).textSelection(.enabled)
            }
            if !notice.isEmpty { Text(notice).font(.caption) }
            composer
            HStack {
                Text(core.configuration.displayName).lineLimit(1)
                Spacer()
                Toggle(core.configuration.usesGemini ? "Allow Gemini camera requests this session" : "Allow HTTPS vision for this session", isOn: $remote)
                    .disabled(studio.busy)
            }.font(.caption)
            Text(remote
                ? "Questions and drawings send the still and recent turns to the configured server. It may retain them. OCR stays local."
                : "Local services only · Live requests freeze one still. A new capture replaces this session’s still, answers and drawing.")
                .font(.caption).foregroundStyle(remote ? Color.orange : Color.secondary)
        }
        .padding(16)
        .background(.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 18))
        .task {
            voice.configuration = sharedVoice.configuration
            voice.configuration.primaryTTS = .system
            voice.configuration.fallbackTTS = .system
            // Prevent the separate desktop observer from sampling the camera window.
            if core.liveViewStatus.state == .requestingPermission {
                await core.stopLiveView()
            } else {
                await core.pauseLiveView()
            }
            await refresh()
        }
        .onChange(of: core.configuration) {
            remote = false
            studio.cancel()
            endVoice()
        }
        .onChange(of: core.activeConversationID) { stop() }
        .onChange(of: scenePhase) {
            if scenePhase != .active {
                if running { studio.pause() }
                endVoice()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didMiniaturizeNotification)) { _ in
            if running { studio.pause() }
            endVoice()
        }
        .onDisappear { stop() }
        .onChange(of: voice.status.phase) {
            if voice.status.phase == .processing {
                voice.markProcessingComplete()
                if canAsk, let transcript = voice.status.lastTranscript { ask(transcript) }
            }
        }
        .alert("Save this answer to long-term memory?", isPresented: Binding(
            get: { note != nil }, set: { if !$0 { note = nil } }), presenting: note) { turn in
            Button("Save text") {
                guard let approved = studio.approvedNote(id: turn.id, confirmed: true) else { return }
                Task {
                    await core.createMemory(title: "Camera observation", content: approved)
                    notice = core.memoryError ?? "Answer saved to Memory."
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { turn in Text("Only the answer will be saved.\n\n\(turn.answer)") }
    }

    private var controls: some View {
        HStack {
            Label(studio.phase.rawValue, systemImage: running ? "video.fill" : "video.slash")
                .foregroundStyle(running ? Color.green : Color.secondary).font(.headline)
            Picker("Camera", selection: $device) {
                if device.isEmpty { Text("Select camera").tag("") }
                ForEach(studio.devices) { item in Text(item.name).tag(item.id) }
            }.labelsHidden().disabled(running)
            Button("Refresh", systemImage: "arrow.clockwise") { Task { await refresh() } }
                .labelStyle(.iconOnly).disabled(running)
            if running {
                Button("Pause") { studio.pause(); endVoice() }
            } else {
                Button(studio.phase == .paused ? "Resume" : "Start camera") { studio.start(device) }
                    .buttonStyle(.borderedProminent).disabled(device.isEmpty || studio.busy)
            }
            Button("Stop & clear", role: .destructive) { stop() }
        }
    }

    private var sourceBar: some View {
        HStack {
            if studio.phase == .live {
                Picker("Source", selection: Binding(get: { studio.showingLive }, set: { studio.selectLive($0) })) {
                    Text("Live").tag(true)
                    if studio.still != nil { Text("Last still").tag(false) }
                }.pickerStyle(.segmented).disabled(studio.busy)
            }
            if let time = studio.capturedAt, !studio.showingLive {
                Text("Still · \(time.formatted(date: .omitted, time: .standard))").font(.caption)
            }
            Spacer()
            if let still = studio.still {
                Menu("Export") {
                    Button("Save captured still…") { export(still) }
                    if let drawing = studio.drawing {
                        Button("Save drawing…") { export(drawing) }
                    }
                }.fixedSize()
            }
            Button("Clear still") { studio.clear(); notice = "" }.disabled(studio.still == nil)
        }
    }

    private var results: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Label("Captured still · session only", systemImage: "lock.shield").foregroundStyle(.cyan)
                if let drawing = studio.drawing {
                    picture(drawing).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 10))
                    Text("Generated drawing · Ask for a change below.").font(.caption)
                }
                if studio.busy {
                    HStack { ProgressView().controlSize(.small); Text("Working…"); Button("Cancel") { studio.cancel() } }
                }
                if studio.turns.isEmpty {
                    Text("Try “What is this?”, “Compare the two objects” or “Draw this in watercolor.”")
                        .foregroundStyle(.secondary)
                }
                ForEach(studio.turns.reversed()) { turn in
                    Divider()
                    Text(turn.question).font(.headline)
                    Text(verbatim: turn.answer).textSelection(.enabled)
                    HStack {
                        Button("Remember answer") { note = turn }
                        Button("Read aloud", systemImage: "speaker.wave.2") { voice.speak(turn.answer) }
                            .labelStyle(.iconOnly).disabled(voice.status.phase == .listening)
                    }.controlSize(.small)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
        }.background(.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 14))
    }

    private var composer: some View {
        HStack {
            Button {
                voiceTask = Task {
                    guard !Task.isCancelled else { return }
                    if voice.status.phase == .listening {
                        _ = await voice.endListeningAndTranscribe()
                    } else { await voice.beginListening() }
                }
            } label: {
                Label(voice.status.phase == .listening ? "Finish" : "Speak", systemImage: "mic.fill")
            }.disabled(!canAsk || [.transcribing, .requestingMicrophone].contains(voice.status.phase))
            if voice.status.phase != .idle {
                VoiceStatusChip().environmentObject(voice)
                Button("Cancel voice") { endVoice() }
            }
            TextField(studio.showingLive ? "Ask about live view…" : "Ask about the still or revise the drawing…",
                      text: $draft).onSubmit { ask(draft) }
            Button("Send") { ask(draft) }.disabled(!canAsk || draft.isEmpty)
        }
    }

    @ViewBuilder private func picture(_ data: Data) -> some View {
        if let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFit()
        }
    }

    private func export(_ data: Data) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "JARVIS.png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let png = NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:]) else {
            notice = "Could not convert the image to PNG."
            return
        }
        do {
            try png.write(to: url, options: .atomic)
            notice = "Image exported."
        } catch { notice = error.localizedDescription }
    }

    private func refresh() async {
        await studio.refresh()
        if !studio.devices.contains(where: { $0.id == device }) { device = studio.devices.first?.id ?? "" }
    }

    private func ask(_ question: String, intent: CameraIntent? = nil) {
        guard canAsk else { return }
        studio.submit(question, route: VisionRoute(core.configuration, allowRemote: remote), intent: intent)
        if question == draft { draft = "" }
        notice = ""
    }

    private func endVoice() {
        voiceTask?.cancel()
        voice.stopSpeaking()
        Task { await voice.cancelListening() }
    }

    private func stop() {
        studio.stop()
        endVoice()
        draft = ""
        remote = false
        note = nil
        notice = ""
    }
}

private struct CameraFeed: View {
    @ObservedObject var preview: CameraPreview

    var body: some View {
        if let data = preview.frame, let image = NSImage(data: data) {
            Image(nsImage: image).resizable().scaledToFit()
        }
    }
}
