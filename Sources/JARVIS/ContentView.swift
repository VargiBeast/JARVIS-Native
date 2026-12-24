import AppKit
import SwiftUI
import JARVISCore
import JARVISServices

/// One assistant and composer, with a live command deck and chronological
/// conversation. Settings, approvals and attachments retain their existing routes.
struct ContentView: View {
    @EnvironmentObject private var runtime: AmbientRuntime
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var intelligence: ApplicationCore
    @EnvironmentObject private var voice: VoiceCoordinator
    @EnvironmentObject private var updater: UpdateController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("jarvis.auroraMovie") private var auroraMovie = true
    @AppStorage("jarvis.space3d") private var space3D = true
    @AppStorage("jarvis.cinematicStartup") private var cinematicStartup = true
    @State private var section = HomeSection.start
    private var showDeck: Bool {
        get { section == .space }
        nonmutating set { section = newValue ? .space : .chat }
    }
    @State private var palette = false
    @AppStorage("jarvis.guide.v3") private var guideSeen = false
    @State private var showGuide = false
    @State private var coreReady = false
    /// Header and message field. Hidden only while the intro turns into the interface.
    @State private var chrome = true
    @State private var windowSize = CGSize.zero
    @State private var deckTurnID: UUID?
    @State private var deckSince = Date()
    @State private var deckWorkspace: WorkspaceKind?
    @State private var deckHover = false
    @State private var deckPinned = false
    private var showStartup: Bool { cinematicStartup && !reduceMotion && !appState.hasPresentedLaunch }
    @State private var history = false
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

    private var mainLayout: some View {
        VStack(spacing: 0) {
            // The space paints the whole window, so everything around it has to lie above it.
            header
                // Rings and planets pass behind the bar, so its words need calm ground.
                .background(CommandPalette.background.opacity(0.80).ignoresSafeArea())
                .opacity(chrome ? 1 : 0).offset(y: chrome ? 0 : -14).zIndex(2)
            Rectangle().fill(.white.opacity(0.09)).frame(height: 1).opacity(chrome ? 1 : 0).zIndex(2)
            if showDeck {
                CommandDeck(battery: runtime.battery, popupKind: showStartup ? nil : deckKind,
                            animationEnabled: !showStartup || coreReady,
                            awaitingLaunch: showStartup, chrome: chrome, window: windowSize, popup: { deckPanel })
            } else if items.isEmpty && !runtime.contextualBusy && !intelligence.isGenerating && runtime.workspace.embeddedKind == nil {
                welcome.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                transcript
            }
            InputBar()
                .frame(maxWidth: 860)
                .padding(.horizontal, 28).padding(.bottom, 22).padding(.top, 11)
                .opacity(chrome ? 1 : 0).offset(y: chrome ? 0 : 18).zIndex(2)
        }
        .frame(minWidth: 760, minHeight: 620)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .coordinateSpace(name: "window")
        .background {
            GeometryReader { geometry in
                Color.clear.onChange(of: geometry.size, initial: true) { _, size in windowSize = size }
            }
        }
        .background {
            ZStack {
                DesktopGlass()
                CommandPalette.background.opacity(0.96)
                RadialGradient(colors: [Color(red: 0.20, green: 0.19, blue: 0.19).opacity(0.40), .clear],
                               center: .topLeading, startRadius: 20, endRadius: 740)
                RadialGradient(colors: [Color(red: 0.13, green: 0.15, blue: 0.22).opacity(0.42), .clear],
                               center: .bottomTrailing, startRadius: 0, endRadius: 550)
            }.ignoresSafeArea()
        }
        .background(TransparentChatWindow())
        .allowsHitTesting(!showStartup)
        .accessibilityHidden(showStartup)
    }

    private var launchLayer: some View {
        mainLayout
        .overlayPreferenceValue(DeckCoreBounds.self) { anchor in
            if showStartup {
                Group {
                    if auroraMovie, let url = Soundscape.auroraURL("mp4") {
                        GeometryReader { geometry in
                            AuroraLaunch(url: url, target: anchor.map { geometry[$0] },
                                         coreReady: $coreReady, chrome: $chrome, finish: finishStartup)
                        }
                    } else {
                        LaunchSequence(battery: runtime.battery, finish: finishStartup)
                    }
                }
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .onAppear {
            if !cinematicStartup || reduceMotion { appState.hasPresentedLaunch = true }
            if active || runtime.workspace.embeddedKind != nil || intelligence.autonomyProgress?.needsApproval == true || runtime.showSettings { finishStartup() }
            if intelligence.isGenerating || runtime.contextualBusy { deckTurnID = latestDeckEvent?.id }
        }
        .onChange(of: showStartup) { _, showing in
            if !showing { coreReady = false; chrome = true }
        }
        .onChange(of: reduceMotion) { _, reduced in
            if reduced { appState.hasPresentedLaunch = true }
        }
        .onChange(of: cinematicStartup) { _, enabled in
            if !enabled { appState.hasPresentedLaunch = true }
        }
    }

    private var deckLifecycle: some View {
        launchLayer
        .onChange(of: showDeck && !showStartup && deckKind?.automaticallyDismisses == true, initial: true) { _, visible in
            runtime.deckTransientPanelVisible = visible
        }
        .onDisappear { runtime.deckTransientPanelVisible = false }
        .onChange(of: runtime.deckDismissRevision) { _, _ in
            deckTurnID = nil; deckPinned = false; deckHover = false
        }
        .onChange(of: runtime.deckPinRevision) { _, _ in
            deckPinned = true
        }
        .onChange(of: runtime.submissionRevision) { _, _ in
            finishStartup()
        }
        .onChange(of: latestDeckEvent?.id) { _, _ in
            guard let newest = latestDeckEvent, newest.createdAt >= deckSince else { return }
            deckTurnID = newest.id
            deckPinned = false; deckHover = false
            finishStartup()
        }
        .onChange(of: intelligence.activeConversationID) { _, _ in
            deckSince = .now; deckTurnID = nil; deckPinned = false; deckHover = false
        }
    }

    private var workspaceLifecycle: some View {
        deckLifecycle
        .onChange(of: intelligence.isGenerating) { _, busy in
            if busy { finishStartup() }
        }
        .onChange(of: runtime.contextualBusy) { _, busy in
            if busy { finishStartup() }
        }
        .task(id: deckExpiryToken) {
            guard showDeck, let kind = deckKind, kind.automaticallyDismisses,
                  !deckPinned, !deckHover, !deckBusy, let target = deckTurnID else { return }
            do { try await Task.sleep(for: .seconds(kind.readingSeconds(characterCount: deckCharacterCount))) }
            catch { return }
            guard !Task.isCancelled, deckTurnID == target, !deckBusy, !deckHover, !deckPinned,
                  deckKind?.automaticallyDismisses == true else { return }
            deckTurnID = nil
        }
        .onChange(of: runtime.showSettings) { _, shown in
            if shown { finishStartup() }
        }
        .onChange(of: intelligence.autonomyProgress?.needsApproval) { _, needsApproval in
            if needsApproval == true { finishStartup() }
        }
        .onReceive(runtime.workspace.$embeddedKind) { kind in
            // Inside Today the mail and calendar are already on screen.
            let inToday = runtime.space.focused == .today
            deckWorkspace = inToday ? nil : kind
            if kind != nil && !inToday { finishStartup(); deckPinned = false; deckHover = false }
        }
        .onChange(of: voice.status.phase) { _, phase in
            if phase != .idle { finishStartup() }
        }
        .preferredColorScheme(.dark)
    }

    private var utilitySheets: some View {
        workspaceLifecycle
        .sheet(isPresented: $runtime.showSettings) {
            utilitySheet("Settings", width: 920) { SettingsView() } close: { runtime.showSettings = false }
        }
        .sheet(isPresented: $showActivity) {
            utilitySheet("Activity") { ActivityView() } close: { showActivity = false }
        }
        .onChange(of: runtime.showMissions) { _, shown in if shown { runtime.showMissions = false; finishStartup(); go(.missions) } }
        .onChange(of: runtime.showRewind) { _, shown in if shown { runtime.showRewind = false; finishStartup(); go(.memory) } }
        .sheet(isPresented: Binding(get: { updater.window && !showStartup && !runtime.showSettings }, set: { updater.window = $0 })) { UpdateSheet(updater: updater) }
        .sheet(isPresented: Binding(get: { updater.finished?.isEmpty == false && !showStartup }, set: { if !$0 { updater.seen() } })) {
            UpdatedSheet(notes: updater.finished ?? []) { updater.seen() }
        }
        .sheet(isPresented: $showGuide, onDismiss: { guideSeen = true }) {
            utilitySheet("New in version 3") { FeatureGuide() } close: { showGuide = false }
        }
        .onChange(of: appState.hasPresentedLaunch, initial: true) { _, done in
            // Let the interface arrive before anything covers it.
            if done && !guideSeen { Task { try? await Task.sleep(for: .seconds(2.5)); showGuide = true } }
            if done && UserDefaults.standard.bool(forKey: "jarvis.start.settings") { runtime.showSettings = true }
            if done && UserDefaults.standard.bool(forKey: "jarvis.start.palette") { palette = true }
            if done && UserDefaults.standard.bool(forKey: "jarvis.start.update") { updater.check() }
            if done && UserDefaults.standard.bool(forKey: "jarvis.start.graphics") { runtime.showGraphics = true }
            if done, let area = UserDefaults.standard.string(forKey: "jarvis.start.core").flatMap(SpaceCore.init) { go(area) }
        }
        .overlay {
            if runtime.showGraphics {
                GraphicsPanel(space: runtime.space) { runtime.showGraphics = false }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: runtime.showGraphics)
        // The panel belongs to the space, so the space has to be there.
        .onChange(of: runtime.showGraphics) { _, shown in if shown { finishStartup(); runtime.space.leave(); section = .space } }
        .onChange(of: section) { _, now in if now != .space { runtime.showGraphics = false } }
        .onReceive(runtime.space.$focused) { if $0 != nil { runtime.showGraphics = false } }
        .overlay {
            if palette { CommandPaletteView(items: paletteItems, ask: { runtime.submit($0) }, close: { palette = false }) }
        }
        .sheet(isPresented: $runtime.showAwareness) {
            utilitySheet("Awareness") { AwarenessView() } close: { runtime.showAwareness = false }
        }
    }

    private var editorSheets: some View {
        utilitySheets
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
    }

    private var deleteDialogPresented: Binding<Bool> {
        Binding<Bool>(
            get: { deletingConversation != nil },
            set: { presented in
                if !presented { deletingConversation = nil }
            }
        )
    }

    var body: some View {
        editorSheets
        .confirmationDialog("Delete this conversation?", isPresented: deleteDialogPresented) {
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

    private func finishStartup() {
        guard !appState.hasPresentedLaunch else { return }
        runtime.space.skipIntro()
        if !chrome { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.9)) { chrome = true } }
        if reduceMotion { appState.hasPresentedLaunch = true }
        else { withAnimation(.easeOut(duration: 0.35)) { appState.hasPresentedLaunch = true } }
    }

     // Resolve only the newest event, rather than sorting the entire
    // conversation at microphone meter frequency.
    private var latestDeckEvent: UnifiedTranscriptItem? {
        let message = intelligence.activeConversation?.messages.last.map { UnifiedTranscriptItem.message($0) }
        let tool = runtime.toolTurns.last(where: { $0.conversationID == intelligence.activeConversationID }).map { UnifiedTranscriptItem.tool($0) }
        if let message, let tool { return tool.createdAt >= message.createdAt ? tool : message }
        return tool ?? message
    }

    private var deckItem: UnifiedTranscriptItem? {
        guard let id = deckTurnID else { return nil }
        if let turn = runtime.toolTurns.first(where: { $0.id == id && $0.conversationID == intelligence.activeConversationID }) { return .tool(turn) }
        return intelligence.activeConversation?.messages.first(where: { $0.id == id }).map { .message($0) }
    }

    private var deckBusy: Bool {
        let phase = voice.status.phase
        let voiceBusy = phase != .idle && phase != .error &&
            !(runtime.continuousVoiceActive && [.listening, .requestingMicrophone].contains(phase))
        return runtime.contextualBusy || intelligence.isGenerating || runtime.switchingToTarget || runtime.approving || voiceBusy
    }

    private var deckKind: DeckPopupKind? {
        if intelligence.autonomyProgress?.needsApproval == true { return .approval }
        if deckWorkspace != nil { return .workspace }
        if let item = deckItem {
            switch item {
            case .message: return .reply
            case .tool(let turn):
                if turn.image != nil { return .visual }
                if turn.document != nil || !turn.cards.isEmpty { return .context }
                return .reply
            }
        }
        if intelligence.isGenerating || runtime.contextualBusy || runtime.switchingToTarget { return .reply }
        return nil
    }

    private var deckCharacterCount: Int {
        switch deckItem {
        case .message(let message): return (message.errorMessage ?? message.content).count
        case .tool(let turn): return turn.response.count
        case nil: return 0
        }
    }

    private var deckExpiryToken: String {
        "\(showDeck)-\(deckKind?.rawValue ?? "")-\(deckTurnID?.uuidString ?? "")-\(deckBusy)-\(deckPinned)-\(deckHover)-\(deckCharacterCount)"
    }

    private func floatDeckPanel(_ kind: DeckPopupKind) {
        if kind == .workspace, let workspace = runtime.workspace.embeddedKind {
            runtime.workspace.show(workspace)
            return
        }
        guard let item = deckItem else { return }
        switch item {
        case .tool(let turn):
            if let document = turn.document {
                runtime.generatedWindows.present(document)
                return
            }
            if let document = DynamicHUDDocument.fallback(request: turn.request, cards: turn.cards) {
                runtime.generatedWindows.present(document)
                return
            }
            floatText(turn.response)
        case .message(let message):
            floatText(message.errorMessage ?? message.content)
        }
    }

    private func floatText(_ text: String) {
        let value = String(text.prefix(1800))
        guard !value.isEmpty else { return }
        let design = HUDDesign(title: "JARVIS response", root: HUDNode(.text, text: value))
        runtime.generatedWindows.present(.init(request: "Response", design: design, speech: value, modelGenerated: false))
    }

    @ViewBuilder private var deckPanel: some View {
        if let kind = deckKind {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Circle().fill(kind == .approval ? Color.orange : CommandPalette.gold).frame(width: 5, height: 5)
                    Text(deckLabel(kind)).font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(1.1)
                        .foregroundStyle(CommandPalette.gold)
                    Spacer(minLength: 4)
                    if kind.automaticallyDismisses {
                        Button {
                            runtime.sounds.play(.click); deckPinned.toggle()
                        } label: {
                            Image(systemName: deckPinned ? "pin.fill" : "pin").foregroundStyle(CommandPalette.muted)
                        }.buttonStyle(.plain).help(deckPinned ? "Allow automatic dismissal" : "Keep this result open")
                        Button { runtime.sounds.play(.navigate); showDeck = false } label: {
                            Image(systemName: "bubble.left.and.bubble.right").foregroundStyle(CommandPalette.muted)
                        }.buttonStyle(.plain).help("Open full conversation")
                    }
                    if kind != .approval {
                        Button { runtime.sounds.play(.navigate); floatDeckPanel(kind) } label: {
                            Image(systemName: "rectangle.portrait.on.rectangle.portrait").foregroundStyle(CommandPalette.muted)
                        }.buttonStyle(.plain).help("Float as movable desktop panel").disabled(deckBusy)
                        Button {
                            runtime.sounds.play(.dismiss)
                            if kind == .workspace { runtime.workspace.closeEmbedded() }
                            deckTurnID = nil; deckPinned = false; deckHover = false
                        } label: {
                            Image(systemName: "xmark").foregroundStyle(CommandPalette.muted)
                        }.buttonStyle(.plain).help("Dismiss panel")
                        .disabled(kind != .workspace && deckBusy)
                    }
                }
                Rectangle().fill(CommandPalette.divider).frame(height: 1)
                if kind == .workspace {
                    EmbeddedWorkspace(workspace: runtime.workspace, compact: true)
                        .frame(maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            if kind == .approval, let progress = intelligence.autonomyProgress,
                               let id = intelligence.autonomyMessageID {
                                Text("Review this computer action before it runs.")
                                    .font(.callout).foregroundStyle(.secondary)
                                InlineActionReview(progress: progress, messageID: id)
                            } else if let item = deckItem {
                                switch item {
                                case .message(let message):
                                    if message.role == .user {
                                        Text(message.content).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                                        if deckBusy { ProgressView().controlSize(.small) }
                                    } else {
                                        responseText(message.errorMessage ?? message.content, status: message.status)
                                        if let review = runtime.actionReviews[message.id] {
                                            InlineActionReview(progress: review, messageID: message.id)
                                        }
                                    }
                                case .tool(let turn):
                                    Text(turn.request).font(.caption).foregroundStyle(CommandPalette.muted).lineLimit(3)
                                    toolContent(turn)
                                }
                            } else {
                                HStack(spacing: 8) {
                                    ProgressView().controlSize(.small)
                                    Text(statusText).foregroundStyle(.secondary)
                                }
                            }
                        }
                        .font(.system(size: 14))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .scrollIndicators(.automatic)
                    .frame(maxHeight: kind == .reply && deckCharacterCount < 240 ? 152 : nil)
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(CommandPalette.elevated.opacity(0.97), in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(CommandPalette.gold.opacity(0.28), lineWidth: 0.8))
            .shadow(color: .black.opacity(0.30), radius: 14, y: 5)
            .frame(maxHeight: .infinity, alignment: .top)
            .onHover { deckHover = $0 }
        }
    }

    private func deckLabel(_ kind: DeckPopupKind) -> String {
        switch kind {
        case .reply: return "J.A.R.V.I.S. / CONVERSATION"
        case .context: return "CONTEXT"
        case .visual: return "VISUAL RESULT"
        case .workspace: return deckWorkspace?.title.uppercased() ?? "WORKSPACE"
        case .approval: return "ACTION REVIEW REQUIRED"
        }
    }

    private var header: some View {
        HStack(spacing: 13) {
            Button { runtime.pressVoiceButton() } label: {
                Image(systemName: runtime.continuousVoiceActive ? "stop.circle" : "waveform.circle")
                    .font(.system(size: 27, weight: .light))
                    .foregroundStyle(CommandPalette.gold)
                    .frame(width: 42, height: 42)
            }.buttonStyle(.plain).help(runtime.continuousVoiceActive ? "End continuous conversation" : "Talk to JARVIS").accessibilityLabel(runtime.continuousVoiceActive ? "End continuous conversation" : "Talk to JARVIS")
            VStack(alignment: .leading, spacing: 3) {
                Text("J.A.R.V.I.S.").font(.system(size: 16, weight: .semibold)).tracking(1.7)
                HStack(spacing: 5) {
                    Circle().fill(intelligence.backendStatus.isConnected ? Color.green : Color.orange).frame(width: 5, height: 5)
                    Text(active ? statusText : intelligence.activeConversation?.title == "New conversation" ? "Personal assistant" : intelligence.activeConversation?.title ?? "Personal assistant")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            // Names when there is room, icons when there is not.
            ViewThatFits(in: .horizontal) { sections(names: true); sections(names: false) }
            if let badge = updater.badge {
                Button { runtime.sounds.play(.navigate); updater.window = true } label: {
                    Label(badge, systemImage: "arrow.down.circle.fill").font(.callout.weight(.medium).monospacedDigit()).foregroundStyle(CommandPalette.gold)
                        .padding(.horizontal, 10).padding(.vertical, 5).background(CommandPalette.gold.opacity(0.14), in: Capsule())
                }.buttonStyle(.plain).fixedSize().help("See what is new and install it")
            }
            Button { palette = true } label: { Image(systemName: "magnifyingglass").frame(width: 27, height: 29) }
                .buttonStyle(.plain).keyboardShortcut("k", modifiers: .command).help("Find anything (⌘K)").accessibilityLabel("Find anything")
            ModelSwitcher()
            Button { runtime.sounds.play(.click); history.toggle() } label: { Image(systemName: "clock.arrow.circlepath").frame(width: 27, height: 29) }
                .buttonStyle(.plain).help("Conversation history").accessibilityLabel("Conversation history")
                .popover(isPresented: $history, arrowEdge: .bottom) { historyPanel }
            Button { runtime.sounds.play(.navigate); runtime.switchConversation(nil); showDeck = true } label: { Image(systemName: "square.and.pencil").frame(width: 27, height: 29) }
                .buttonStyle(.plain).help("New conversation").accessibilityLabel("New conversation")
            Menu {
                Button("Settings…", systemImage: "gearshape") { runtime.sounds.play(.navigate); runtime.showSettings = true }
                    .keyboardShortcut(",", modifiers: .command)
                Button("Graphics…", systemImage: "cube.transparent") { runtime.sounds.play(.navigate); runtime.showGraphics = true }
                    .disabled(!space3D)
                Button("What's new", systemImage: "sparkles") { showGuide = true }
                Section("Now") {
                    if runtime.focus != nil {
                        Button("End focus session", systemImage: "moon.zzz") { runtime.submit("stop focus") }
                    } else {
                        Button("Focus for 45 minutes", systemImage: "moon") { runtime.focusNow() }
                    }
                    Button("Desktop HUD", systemImage: "rectangle.on.rectangle") { runtime.sounds.play(.navigate); runtime.dashboard.show(runtime: runtime) }
                        .keyboardShortcut("h", modifiers: [.command, .shift])
                    Button("Hand gestures (uses camera)", systemImage: "hand.raised") { showDeck = true; runtime.toggleHands() }
                        .disabled(!space3D)
                }
                Section("Go to") {
                    ForEach(SpaceCore.allCases) { area in
                        Button(area.title, systemImage: area.icon) { runtime.sounds.play(.navigate); go(area) }
                    }
                }
                Section("Look back") {
                    Button("Activity", systemImage: "list.bullet") { runtime.sounds.play(.navigate); showActivity = true }
                    Button("Awareness", systemImage: "bell") { runtime.sounds.play(.navigate); runtime.showAwareness = true }
                }
                Section("App") {
                    Button("Replay intro", systemImage: "play.circle", action: replayIntro)
                        .disabled(reduceMotion || !cinematicStartup || active || intelligence.autonomyProgress?.needsApproval == true)
                    Button("Check for updates…", systemImage: "arrow.triangle.2.circlepath") { runtime.sounds.play(.click); updater.check() }
                }
            } label: { Image(systemName: "ellipsis.circle").font(.system(size: 18)).frame(width: 27, height: 29) }
                .menuStyle(.borderlessButton).fixedSize().help("More").accessibilityLabel("More")
        }.padding(.horizontal, 24).padding(.top, 25).padding(.bottom, 13)
    }

    private func go(_ area: SpaceCore) { section = .space; runtime.space.fly(to: area) }

    private func replayIntro() {
        showDeck = true; deckTurnID = nil; deckPinned = false; deckHover = false; appState.hasPresentedLaunch = false
    }

    private func sections(names: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(HomeSection.allCases) { item in
                Button { runtime.sounds.play(.navigate); if item == .space { runtime.space.leave() }; section = item } label: {
                    HStack(spacing: 6) {
                        Image(systemName: item.icon)
                        if names { Text(item.title).fixedSize() }
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(section == item ? CommandPalette.ivory : CommandPalette.muted)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(section == item ? CommandPalette.gold.opacity(0.18) : .clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(item.key, modifiers: .command)
                .help(item.title)
                .accessibilityLabel(item.title).accessibilityAddTraits(section == item ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.white.opacity(0.06), in: Capsule())
    }

    private var paletteItems: [PaletteItem] {
        func flag(_ title: String, _ icon: String, _ words: String, _ path: WritableKeyPath<AmbientPreferences, Bool>) -> PaletteItem {
            let on = runtime.preferences[keyPath: path]
            return PaletteItem(title: (on ? "Turn off " : "Turn on ") + title, icon: icon, keywords: words) { runtime.preferences[keyPath: path].toggle() }
        }
        return [
            PaletteItem(title: "Space", icon: HomeSection.space.icon, keywords: "home deck core", keys: "⌘1") { runtime.space.leave(); section = .space },
            PaletteItem(title: "Chat", icon: HomeSection.chat.icon, keywords: "conversation messages", keys: "⌘2") { section = .chat },
            PaletteItem(title: "Today", icon: SpaceCore.today.icon, keywords: "mail inbox calendar briefing") { go(.today) },
            PaletteItem(title: "Missions", icon: SpaceCore.missions.icon, keywords: "goals background oppdrag approve") { go(.missions) },
            PaletteItem(title: "Memory", icon: SpaceCore.memory.icon, keywords: "rewind history habits yesterday notes remember") { go(.memory) },
            PaletteItem(title: "Voice", icon: SpaceCore.voice.icon, keywords: "microphone listening sound speech") { go(.voice) },
            PaletteItem(title: "Mind", icon: SpaceCore.mind.icon, keywords: "model gemini ollama council tools speed") { go(.mind) },
            PaletteItem(title: "Devices", icon: SpaceCore.devices.icon, keywords: "iphone mac battery cpu calls") { go(.devices) },
            PaletteItem(title: "New conversation", icon: "square.and.pencil", keywords: "chat start") { runtime.switchConversation(nil); section = .space },
            PaletteItem(title: "Settings", icon: "gearshape", keywords: "preferences options innstillinger", keys: "⌘,") { runtime.showSettings = true },
            PaletteItem(title: "Graphics", icon: "cube.transparent", keywords: "quality ultra shadows reflections light resolution grafikk") { runtime.showGraphics = true },
            PaletteItem(title: runtime.focus == nil ? "Focus for 45 minutes" : "End focus session", icon: "moon", keywords: "guardian concentrate") {
                if runtime.focus == nil { runtime.focusNow() } else { runtime.submit("stop focus") }
            },
            PaletteItem(title: "Live mic", icon: "waveform.circle", keywords: "talk voice listen") { runtime.toggleContinuousVoice() },
            PaletteItem(title: "Stop everything", icon: "stop.circle", keywords: "emergency cancel", keys: "⇧⌘.") { runtime.stopAll() },
            PaletteItem(title: "Hand gestures", icon: "hand.raised", keywords: "camera") { section = .space; runtime.toggleHands() },
            PaletteItem(title: "Desktop HUD", icon: "rectangle.on.rectangle", keywords: "float panel", keys: "⇧⌘H") { runtime.dashboard.show(runtime: runtime) },
            PaletteItem(title: "Activity", icon: "list.bullet", keywords: "log") { showActivity = true },
            PaletteItem(title: "What's new", icon: "sparkles", keywords: "guide version 3 setup") { showGuide = true },
            flag("the Observer", "eye", "screen watch", \.observerEnabled),
            flag("the room listener", "ear", "sound hear", \.earsEnabled),
            flag("Ghost Mode", "hand.raised.square", "preview ask", \.ghostMode),
            PaletteItem(title: updater.badge ?? "Check for updates", icon: "arrow.triangle.2.circlepath", keywords: "version update new oppdater check for updates") { updater.check() }
        ]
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
            Button { runtime.pressVoiceButton() } label: {
CommandCore(level: voice.status.phase == .listening ? voice.status.inputLevel : voice.outputLevel, phase: intelligence.isGenerating || runtime.contextualBusy ? .processing : voice.status.phase)
                    .frame(width: 150, height: 150)
            }.buttonStyle(.plain).help(runtime.continuousVoiceActive ? "End continuous conversation" : "Start listening")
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
                Image(systemName: icon).foregroundStyle(CommandPalette.gold.opacity(0.85)).frame(width: 23)
                Text(label).font(.callout).lineLimit(2)
                Spacer(minLength: 2)
                Image(systemName: "arrow.up.right").font(.caption2).foregroundStyle(.secondary)
            }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .jarvisGlass(cornerRadius: 17, tint: CommandPalette.gold.opacity(0.2), interactive: true, glowIntensity: 0.48)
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
                                    toolContent(turn)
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
    @ViewBuilder private func toolContent(_ turn: SessionToolTurn) -> some View {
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
                .font(.system(size: 17, weight: .medium)).foregroundStyle(CommandPalette.gold)
                .frame(width: 32, height: 32)
                .background(.white.opacity(0.07), in: Circle())
                .overlay(Circle().stroke(CommandPalette.gold.opacity(0.26)))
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
                Button("New", systemImage: "plus") { history = false; runtime.switchConversation(nil); showDeck = true }
            }
            ScrollView {
                VStack(spacing: 4) {
                    ForEach(intelligence.conversations) { conversation in
                        Button {
                            history = false; runtime.switchConversation(conversation.id); showDeck = false
                        } label: {
                            HStack {
                                Image(systemName: "bubble.left")
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(conversation.messages.isEmpty ? runtime.toolTurns.first(where: { $0.conversationID == conversation.id })?.request ?? conversation.title : conversation.title)
                                        .lineLimit(1)
                                    Text(conversation.updatedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if conversation.id == intelligence.activeConversationID { Image(systemName: "checkmark").foregroundStyle(CommandPalette.gold) }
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
    private func utilitySheet<Body: View>(_ title: String, width: CGFloat = 740, @ViewBuilder content: () -> Body, close: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            HStack { Text(title).font(.title2.weight(.semibold)); Spacer(); Button("Done", action: close).keyboardShortcut(.cancelAction) }
                .padding(18)
            Divider()
            content()
        }.frame(width: width, height: 640)
            .background(.regularMaterial)
    }
}

private struct EmbeddedWorkspace: View {
    @ObservedObject var workspace: NativeWorkspace
    var compact = false
    var body: some View {
        if workspace.embeddedKind != nil {
            workspace.embeddedContent()
                .frame(height: compact ? nil : workspace.embeddedExpanded ? 580 : 420)
                .jarvisGlass(cornerRadius: 22, tint: CommandPalette.gold.opacity(0.15), glowIntensity: 0.6)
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

/// A layered energy sphere. Motion indicates state; only captured/played
/// amplitude drives the reactive surface. No invented audio waveform.
struct AmbientCore: View {
    let level: Float
    let active: Bool
    var phase: VoicePhase = .idle
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var scenePhase
    private var audible: Bool { phase == .listening || phase == .speaking }
    private var thinking: Bool { phase == .processing || phase == .transcribing || phase == .requestingMicrophone }
    private var accent: Color {
        if phase == .error { return .orange }
        if phase == .listening { return Color(red: 0.32, green: 0.95, blue: 0.86) }
        if thinking { return Color(red: 0.49, green: 0.62, blue: 1) }
        return Color(red: 0.24, green: 0.77, blue: 1)
    }
    var body: some View {
        GeometryReader { geometry in
            let d = min(geometry.size.width, geometry.size.height)
            TimelineView(.animation(minimumInterval: active ? 1.0 / 30 : 1.0 / 12,
                                    paused: reduced || scenePhase != .active)) { timeline in
                let t = reduced ? 0 : timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 120)
                let amp = audible ? Double(VoiceAudio.meter(level)) : 0
                let drift = reduced ? 0 : sin(t * (thinking ? 1.8 : 0.7))
                ZStack {
                    Circle().fill(RadialGradient(colors: [accent.opacity(0.09 + amp * 0.20), .blue.opacity(0.05), .clear],
                                                  center: .center, startRadius: d * 0.12, endRadius: d * 0.5))
                    Circle().strokeBorder(accent.opacity(0.15 + amp * 0.18), lineWidth: max(0.6, d * 0.006)).padding(d * 0.035)
                    Circle().strokeBorder(.white.opacity(0.09), lineWidth: 0.7).padding(d * 0.105)
                    Circle().fill(RadialGradient(colors: [Color(red: 0.19, green: 0.53, blue: 0.70), Color(red: 0.035, green: 0.15, blue: 0.26), Color(red: 0.008, green: 0.025, blue: 0.06)],
                                                  center: .init(x: 0.35, y: 0.29), startRadius: 0, endRadius: d * 0.39))
                        .overlay(Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.65), accent.opacity(0.1), accent.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: max(0.7, d * 0.008)))
                        .padding(d * (0.20 - amp * 0.035))
                        .shadow(color: accent.opacity(0.25 + amp * 0.35), radius: d * (0.055 + amp * 0.055))
                    Canvas { context, size in
                        let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                        for index in 0..<4 {
                            let base = d * (0.25 + Double(index) * 0.047)
                            var path = Path()
                            for point in 0...96 {
                                let angle = Double(point) / 96 * 2 * .pi
                                let breathing = sin(angle * Double(3 + index) + t * (0.5 + Double(index) * 0.19))
                                let radius = base + d * (0.005 + amp * 0.034) * breathing
                                let yRadius = radius * (0.50 + Double(index) * 0.12)
                                let x = radius * cos(angle)
                                let y = yRadius * sin(angle)
                                let tilt = -0.55 + Double(index) * 0.39 + drift * 0.09
                                let p = CGPoint(x: center.x + x * cos(tilt) - y * sin(tilt), y: center.y + x * sin(tilt) + y * cos(tilt))
                                if point == 0 { path.move(to: p) } else { path.addLine(to: p) }
                            }
                            context.stroke(path, with: .color(accent.opacity(0.18 + amp * 0.37 + Double(index) * 0.025)),
                                           style: StrokeStyle(lineWidth: max(0.6, d * (0.006 + amp * 0.003)), lineCap: .round))
                        }
                    }
                    Circle().fill(RadialGradient(colors: [.white.opacity(0.92), accent.opacity(0.64), .clear], center: .center, startRadius: 0, endRadius: d * (0.12 + amp * 0.04)))
                        .padding(d * 0.34)
                        .opacity(0.68 + amp * 0.32)
                    if phase == .error {
                        Image(systemName: "exclamationmark").font(.system(size: max(9, d * 0.16), weight: .semibold)).foregroundStyle(.white)
                    }
                }.frame(width: d, height: d)
                .animation(.easeOut(duration: 0.18), value: phase)
            }
        }
        .accessibilityLabel("JARVIS voice core")
        .accessibilityValue(phase.rawValue)
    }
}
