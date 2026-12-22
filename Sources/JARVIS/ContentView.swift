import AppKit
import SwiftUI
import JARVISCore
import JARVISServices

/// The sole assistant surface: chronological messages, live tools, review and
/// attachments. Settings and history are utility popovers/sheets, not workspaces.
struct ContentView: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var intelligence: ApplicationCore
    @EnvironmentObject private var voice: VoiceCoordinator
    @State private var history = false
    @State private var memory = false
    @State private var showActivity = false
    @State private var editingConversation: Conversation?
    @State private var titleDraft = ""
    @State private var deletingConversation: Conversation?
    @State private var noteText = ""
    @State private var noteTitle = ""
    @State private var savingNote = false
    private var items: [UnifiedTranscriptItem] {
        UnifiedTranscriptItem.merge(conversation: intelligence.activeConversation, toolTurns: runtime.toolTurns)
    }
    private var active: Bool {
        runtime.contextualBusy || intelligence.isGenerating || runtime.switchingToTarget || voice.status.phase != .idle
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(.white.opacity(0.09)).frame(height: 1)
            if items.isEmpty && !runtime.contextualBusy && !intelligence.isGenerating && runtime.workspace.embeddedKind == nil {
                welcome.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                transcript
            }
            InputBar()
                .frame(maxWidth: 860)
                .padding(.horizontal, 28).padding(.bottom, 22).padding(.top, 11)
        }
        .frame(minWidth: 760, minHeight: 620)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                DesktopGlass()
                Color(red: 0.018, green: 0.033, blue: 0.053).opacity(0.68)
                RadialGradient(colors: [Color(red: 0.08, green: 0.37, blue: 0.55).opacity(0.22), .clear],
                               center: .topLeading, startRadius: 0, endRadius: 590)
                RadialGradient(colors: [.blue.opacity(0.11), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 500)
            }.ignoresSafeArea()
        }
        .background(TransparentChatWindow())
        .preferredColorScheme(.dark)
        .sheet(isPresented: $runtime.showSettings) {
            utilitySheet("Settings") { SettingsView() } close: { runtime.showSettings = false }
        }
        .sheet(isPresented: $memory) {
            utilitySheet("Memory") { MemoryView() } close: { memory = false }
        }
        .sheet(isPresented: $showActivity) {
            utilitySheet("Activity") { ActivityView() } close: { showActivity = false }
        }
        .sheet(item: $editingConversation) { conversation in
            VStack(alignment: .leading, spacing: 13) {
                Text("Rename conversation").font(.headline)
                TextField("Title", text: $titleDraft)
                HStack {
                    Button("Cancel") { editingConversation = nil }
                    Spacer()
                    Button("Save") {
                        Task { await intelligence.renameConversation(conversation.id, title: titleDraft); editingConversation = nil }
                    }.buttonStyle(.borderedProminent).disabled(titleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.padding(20).frame(width: 400)
        }
        .sheet(isPresented: $savingNote) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Save a long-term note").font(.headline)
                Text("Review before adding to memory.").font(.caption).foregroundStyle(.secondary)
                TextField("Title", text: $noteTitle)
                TextEditor(text: $noteText).frame(height: 150)
                if let error = intelligence.memoryError { Text(error).foregroundStyle(.orange).font(.caption) }
                HStack {
                    Button("Cancel") { savingNote = false }
                    Spacer()
                    Button("Save note") {
                        Task { await intelligence.createMemory(title: noteTitle, content: noteText); if intelligence.memoryError == nil { savingNote = false } }
                    }.buttonStyle(.borderedProminent).disabled(noteTitle.isEmpty || noteText.isEmpty)
                }
            }.padding(20).frame(width: 460)
        }
        .confirmationDialog("Delete this conversation?", isPresented: Binding(get: { deletingConversation != nil }, set: { if !$0 { deletingConversation = nil } })) {
            Button("Delete conversation", role: .destructive) {
                if let conversation = deletingConversation {
                    runtime.removeSessionHistory(conversation.id)
                    Task { await intelligence.deleteConversation(conversation.id) }
                }
                deletingConversation = nil
            }
        }
        .onChange(of: appState.selectedDestination) { _, selection in
            if selection == .settings {
                runtime.showSettings = true; appState.selectedDestination = .home
            }
        }
    }

    private var header: some View {
        HStack(spacing: 13) {
            Button { runtime.listen() } label: {
                AmbientCore(level: voice.status.phase == .listening ? voice.status.inputLevel : voice.outputLevel, active: active)
                    .frame(width: 42, height: 42)
            }.buttonStyle(.plain).help("Talk to JARVIS").accessibilityLabel("Talk to JARVIS")
            VStack(alignment: .leading, spacing: 3) {
                Text("J.A.R.V.I.S.").font(.system(size: 16, weight: .semibold)).tracking(1.7)
                HStack(spacing: 5) {
                    Circle().fill(intelligence.backendStatus.isConnected ? Color.green : Color.orange).frame(width: 5, height: 5)
                    Text(active ? statusText : intelligence.activeConversation?.title == "New conversation" ? "Personal assistant" : intelligence.activeConversation?.title ?? "Personal assistant")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            ModelSwitcher()
            Button { history.toggle() } label: { Image(systemName: "clock.arrow.circlepath").frame(width: 27, height: 29) }
                .buttonStyle(.plain).help("Conversation history").accessibilityLabel("Conversation history")
                .popover(isPresented: $history, arrowEdge: .bottom) { historyPanel }
            Button { runtime.switchConversation(nil) } label: { Image(systemName: "square.and.pencil").frame(width: 27, height: 29) }
                .buttonStyle(.plain).help("New conversation").accessibilityLabel("New conversation")
            Menu {
                Button("Settings", systemImage: "gearshape") { runtime.showSettings = true }
                Button("Manage memory", systemImage: "brain") { memory = true }
                Button("Activity log", systemImage: "list.bullet") { showActivity = true }
                Button("Assistant capabilities", systemImage: "info.circle") { runtime.submit("What can you do?") }
            } label: { Image(systemName: "ellipsis.circle").font(.system(size: 18)).frame(width: 27, height: 29) }
                .menuStyle(.borderlessButton).fixedSize().help("Assistant preferences")
        }.padding(.horizontal, 24).padding(.top, 25).padding(.bottom, 13)
    }

    private var statusText: String {
        if runtime.switchingToTarget { return "Switch to target window" }
        if runtime.contextualBusy { return "Composing response" }
        if intelligence.isGenerating { return "Working" }
        return voice.status.phase.rawValue.capitalized
    }

    private var welcome: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 8)
            Button { runtime.listen() } label: {
                AmbientCore(level: voice.status.phase == .listening ? voice.status.inputLevel : voice.outputLevel, active: active)
                    .frame(width: 150, height: 150)
            }.buttonStyle(.plain).help("Start listening")
            VStack(spacing: 8) {
                Text(active ? statusText : "Ready when you are.").font(.system(size: 34, weight: .light, design: .rounded))
                Text("Speak or type. Your assistant, tools and context in one conversation.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    suggestion("Brief me on recent emails", "envelope", "Show my recent emails")
                    suggestion("What’s on my calendar?", "calendar", "What's on my calendar today?")
                }
                HStack(spacing: 10) {
                    suggestion("How is my Mac doing?", "cpu", "How is my Mac performing?")
                    suggestion("Check my devices", "iphone", "How much battery does my iPhone have?")
                }
            }.frame(maxWidth: 620)
            Spacer(minLength: 8)
        }.padding(.horizontal, 28).padding(.vertical, 12)
    }
    private func suggestion(_ label: String, _ icon: String, _ prompt: String) -> some View {
        Button { runtime.submit(prompt) } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(.cyan.opacity(0.85)).frame(width: 23)
                Text(label).font(.callout).lineLimit(2)
                Spacer(minLength: 2)
                Image(systemName: "arrow.up.right").font(.caption2).foregroundStyle(.secondary)
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .jarvisGlass(cornerRadius: 17, tint: .cyan.opacity(0.2), interactive: true, glowIntensity: 0.48)
        }.buttonStyle(.plain).accessibilityLabel(prompt)
    }

    private var transcript: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 23) {
                    ForEach(items) { item in
                        switch item {
                        case .message(let message):
                            if message.role == .user { userBubble(message.content) }
                            else {
                                assistantBlock {
                                    responseText(message.errorMessage ?? message.content, status: message.status)
                                        .contextMenu {
                                            if message.status == .complete && !message.content.isEmpty {
                                                Button("Save as memory note") { noteTitle = "Conversation note"; noteText = message.content; savingNote = true }
                                            }
                                        }
                                    if let review = runtime.actionReviews[message.id] {
                                        InlineActionReview(progress: review, messageID: message.id)
                                    }
                                }
                            }
                        case .tool(let turn):
                            VStack(alignment: .leading, spacing: 19) {
                                userBubble(turn.request)
                                assistantBlock {
                                    if turn.state == .running { HStack { ProgressView().controlSize(.small); Text(turn.response).foregroundStyle(.secondary) } }
                                    else if !turn.response.isEmpty { Text(turn.response).textSelection(.enabled).foregroundStyle(turn.state == .failed ? Color.orange : Color.white.opacity(0.9)) }
                                    if let document = turn.document {
                                        DynamicHUDCard(document: document, float: { runtime.generatedWindows.present(document) },
                                                       refresh: { runtime.refreshDocument(document) },
                                                       details: { topic in runtime.openWorkspace(topic == .mail ? .mail : .calendar) })
                                    } else {
                                        ForEach(turn.cards) { card in
                                            ChatContextCard(presentation: card, float: { runtime.hud.present(card) },
                                                            details: [.mail, .calendar].contains(card.topic) ? {
                                                runtime.openWorkspace(card.topic == .mail ? .mail : .calendar)
                                            } : nil)
                                        }
                                    }
                                    if let data = turn.image, let image = NSImage(data: data) {
                                        Image(nsImage: image).resizable().scaledToFit().frame(maxHeight: 420)
                                            .clipShape(RoundedRectangle(cornerRadius: 18))
                                    }
                                }
                            }
                        }
                    }
                    EmbeddedWorkspace(workspace: runtime.workspace)
                    if items.isEmpty && active {
                        assistantBlock { Text(statusText).foregroundStyle(.secondary) }
                    }
                    Color.clear.frame(height: 1).id("latest")
                }
                .frame(maxWidth: 820, alignment: .leading)
                .padding(.horizontal, 30).padding(.vertical, 26)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .scrollIndicators(.visible)
            .onChange(of: items.count) { _, _ in reader.scrollTo("latest", anchor: .bottom) }
            .onChange(of: intelligence.activeConversationID) { _, _ in reader.scrollTo("latest", anchor: .bottom) }
            .overlay(alignment: .bottomTrailing) {
                Button { reader.scrollTo("latest", anchor: .bottom) } label: {
                    Image(systemName: "arrow.down").frame(width: 32, height: 32)
                        .background(.regularMaterial, in: Circle()).overlay(Circle().stroke(.white.opacity(0.18)))
                }.buttonStyle(.plain).help("Jump to latest response").padding(10)
            }
        }
    }
    private func userBubble(_ text: String) -> some View {
        HStack(alignment: .top) {
            Spacer(minLength: 45)
            Text(text).font(.system(size: 15)).textSelection(.enabled)
                .padding(.horizontal, 17).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 20).fill(Color(red: 0.13, green: 0.37, blue: 0.58).opacity(0.38)))
                .jarvisGlass(cornerRadius: 20, tint: .blue.opacity(0.25), glowIntensity: 0.48)
        }
    }
    private func assistantBlock<Body: View>(@ViewBuilder content: () -> Body) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "waveform")
                .font(.system(size: 17, weight: .medium)).foregroundStyle(.cyan)
                .frame(width: 32, height: 32)
                .background(.white.opacity(0.07), in: Circle())
                .overlay(Circle().stroke(.cyan.opacity(0.26)))
            VStack(alignment: .leading, spacing: 12) { content() }
                .font(.system(size: 15)).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 5)
        }.padding(.trailing, 18)
    }
    @ViewBuilder private func responseText(_ text: String, status: MessageStatus) -> some View {
        if text.isEmpty && status == .streaming {
            HStack(spacing: 9) { ProgressView().controlSize(.small); Text("Thinking…").foregroundStyle(.secondary) }
        } else { Text(text).textSelection(.enabled).foregroundStyle(status == .failed ? Color.orange : Color.white.opacity(0.92)) }
        if status == .cancelled { Text("Stopped").font(.caption).foregroundStyle(.secondary) }
    }

    private var historyPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Conversations").font(.headline)
                Spacer()
                Button("New", systemImage: "plus") { history = false; runtime.switchConversation(nil) }
            }
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(intelligence.conversations) { conversation in
                        Button {
                            history = false; runtime.switchConversation(conversation.id)
                        } label: {
                            HStack {
                                Image(systemName: "bubble.left")
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(conversation.messages.isEmpty ? runtime.toolTurns.first(where: { $0.conversationID == conversation.id })?.request ?? conversation.title : conversation.title)
                                        .lineLimit(1)
                                    Text(conversation.updatedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if conversation.id == intelligence.activeConversationID { Image(systemName: "checkmark").foregroundStyle(.cyan) }
                            }.padding(9).background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
                        }.buttonStyle(.plain)
                            .contextMenu {
                                Button("Rename") { history = false; titleDraft = conversation.title; editingConversation = conversation }
                                Button(conversation.isSaved ? "Unsave" : "Save conversation") {
                                    Task { await intelligence.setConversationSaved(conversation.id, isSaved: !conversation.isSaved) }
                                }
                                Button("Delete", role: .destructive) { history = false; deletingConversation = conversation }
                            }
                    }
                }
            }.frame(maxHeight: 310)
            Text("Connected context stays in this session; regular conversations use your existing memory settings.")
                .font(.caption2).foregroundStyle(.secondary)
        }.padding(16).frame(width: 340)
    }
    private func utilitySheet<Body: View>(_ title: String, @ViewBuilder content: () -> Body, close: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            HStack { Text(title).font(.title2.weight(.semibold)); Spacer(); Button("Done", action: close).keyboardShortcut(.cancelAction) }
                .padding(18)
            Divider()
            content()
        }.frame(minWidth: 600, idealWidth: 780, minHeight: 480, idealHeight: 680)
            .background(.regularMaterial)
    }
}

private struct EmbeddedWorkspace: View {
    @ObservedObject var workspace: NativeWorkspace
    var body: some View {
        if workspace.embeddedKind != nil {
            workspace.embeddedContent()
                .frame(height: workspace.embeddedExpanded ? 580 : 420)
                .jarvisGlass(cornerRadius: 22, tint: .cyan.opacity(0.15), glowIntensity: 0.6)
        }
    }
}

/// Allow the real desktop blur to show through the main NSWindow.
private struct TransparentChatWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.isOpaque = false
            window.backgroundColor = .clear
            window.titlebarAppearsTransparent = true
        }
    }
}

struct AmbientCore: View {
    let level: Float
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        GeometryReader { geo in
            let d = min(geo.size.width, geo.size.height)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduced || !active || scenePhase != .active)) { tick in
                let phase = reduced || !active ? 0 : tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 8) / 8
                let amp = CGFloat(min(1, max(0, level)))
                ZStack {
                    Circle().fill(RadialGradient(colors: [.cyan.opacity(0.17 + Double(amp) * 0.24), .blue.opacity(0.06), .clear],
                                                  center: .center, startRadius: 0, endRadius: d * 0.5))
                    Circle().strokeBorder(.cyan.opacity(0.22), lineWidth: max(0.7, d * 0.007)).padding(d * 0.09)
                    Circle().trim(from: 0.04, to: 0.68)
                        .stroke(AngularGradient(colors: [.clear, .cyan, .white, .cyan.opacity(0.5)], center: .center),
                                style: StrokeStyle(lineWidth: max(1, d * 0.012), lineCap: .round))
                        .rotationEffect(.degrees(phase * 360)).padding(d * 0.12)
                        .shadow(color: .cyan.opacity(0.75), radius: d * 0.04)
                    Circle().fill(.ultraThinMaterial).overlay(Circle().strokeBorder(.white.opacity(0.23), lineWidth: 0.8))
                        .padding(d * (0.25 - amp * 0.055))
                    Image(systemName: "waveform")
                        .font(.system(size: d * (0.2 + amp * 0.06), weight: .light))
                        .foregroundStyle(.white)
                        .shadow(color: .cyan.opacity(0.65), radius: 6)
                }.frame(width: d, height: d)
            }
        }
    }
}
