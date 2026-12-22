import AppKit
import AVFoundation
import ApplicationServices
import Combine
import CoreGraphics
import EventKit
import ServiceManagement
import SwiftUI
import JARVISCore
import JARVISServices

@MainActor
final class AmbientRuntime: ObservableObject {
    private let preferenceStore = NativePreferenceStore()
    @Published private(set) var preferenceSaveError: String?
    @Published var prefersContinuousVoice = NativePreferenceStore().prefersContinuousVoice {
        didSet {
            preferenceStore.saveContinuousVoice(prefersContinuousVoice)
            if !prefersContinuousVoice && continuousVoiceActive { stopContinuousVoice() }
        }
    }
    /// An explicitly activated conversation. Never persisted or resumed on unlock.
    @Published private(set) var continuousVoiceActive = false
    private var acceptsVoiceTranscript = false
    @Published private(set) var voiceSubmissionPending = false
    private var voiceSubmissionTask: Task<Void, Never>?
    private var shouldSpeakReplies: Bool { voice.configuration.autoSpeakEnabled || continuousVoiceActive }
    let updater = UpdateController()
    let remoteBridge = RemoteBridge()
    let mobileBridge = MobileBridge()
    let dashboard = DesktopDashboard()
    let appState = AppState()
    let intelligence: ApplicationCore
    let voice: VoiceCoordinator
    let workspace = NativeWorkspace()
    let battery = BatteryLink()
    let hud = BriefHUD()
    let generatedWindows = DynamicHUDWindows()
    @Published var generatedHUDEnabled = UserDefaults.standard.object(forKey: "jarvis.ambient.generatedHUD") as? Bool ?? true {
        didSet { UserDefaults.standard.set(generatedHUDEnabled, forKey: "jarvis.ambient.generatedHUD") }
    }
    private var latestDocumentTurn: SessionToolTurn? {
        toolTurns.last { $0.conversationID == intelligence.activeConversationID && $0.document != nil && $0.state == .complete }
    }

    let camera = CameraStudio()
    @Published private(set) var toolTurns: [SessionToolTurn] = []
    @Published private(set) var submissionRevision: UInt64 = 0
    var deckTransientPanelVisible = false
    @Published private(set) var deckDismissRevision: UInt64 = 0
    @Published private(set) var deckPinRevision: UInt64 = 0
    @Published var cameraOpen = false
    @Published var cameraAttached = false
    @Published var cameraCloudConsent = false
    @Published var screenOpen = false
    @Published var computerPreview = true
    @Published private(set) var approving = false
    @Published var showSettings = false
    @Published var floatCards = UserDefaults.standard.bool(forKey: "jarvis.ambient.floatCards") {
        didSet { UserDefaults.standard.set(floatCards, forKey: "jarvis.ambient.floatCards") }
    }
    private var contextTurnID: UUID?
    private var cameraTurnID: UUID?
    private var lastCameraReply: UUID?
    private var approvalTask: Task<Void, Never>?
    private var computerRequest: Task<Void, Never>?
    @Published private(set) var switchingToTarget = false
    @Published private(set) var actionReviews: [UUID: AutonomyTaskProgress] = [:]

    private func beginTurn(_ request: String) -> UUID {
        let turn = SessionToolTurn(conversationID: intelligence.activeConversationID, request: request)
        toolTurns.append(turn)
        if toolTurns.count > 60 { toolTurns.removeFirst(toolTurns.count - 60) }
        return turn.id
    }
    private func updateTurn(_ id: UUID?, response: String, state: SessionToolTurn.State,
                            cards: [HUDPresentation]? = nil, document: DynamicHUDDocument? = nil, image: Data? = nil, workspace: WorkspaceKind? = nil) {
        guard let id, let index = toolTurns.firstIndex(where: { $0.id == id }) else { return }
        toolTurns[index].response = response
        toolTurns[index].state = state
        if let cards { toolTurns[index].cards = cards }
        if let document { toolTurns[index].document = document }
        if let image, image.count <= 8_000_000 {
            // Keep at most three image results in memory.
            let previous = toolTurns.indices.filter { toolTurns[$0].image != nil && $0 != index }
            for old in previous.dropLast(2) { toolTurns[old].image = nil }
            toolTurns[index].image = image
        }
        if let workspace { toolTurns[index].workspace = workspace }
    }
    func openWorkspace(_ kind: WorkspaceKind) {
        workspace.showEmbedded(kind)
    }
    func removeSessionHistory(_ id: UUID) {
        if id == intelligence.activeConversationID { cancelSessionWork() }
        toolTurns.removeAll { $0.conversationID == id }
    }
    func switchConversation(_ id: UUID?) {
        cancelSessionWork()
        if let id { intelligence.selectConversation(id) } else { intelligence.createConversation() }
    }
    private func cancelSessionWork() {
        continuousVoiceActive = false; acceptsVoiceTranscript = false
        resumeTask?.cancel(); voiceSubmissionTask?.cancel(); voiceSubmissionTask = nil; voiceSubmissionPending = false
        cancelContext(); approvalTask?.cancel(); approving = false
        computerRequest?.cancel(); switchingToTarget = false
        detachCamera(); screenOpen = false; workspace.closeEmbedded(); hud.dismissAll(); generatedWindows.dismissAll()
        lastTopic = nil; contextualResponse = ""; voice.stopSpeaking()
        Task { await voice.cancelListening(); await intelligence.stopLiveView() }
    }
    func detachCamera() {
        updateTurn(cameraTurnID, response: "Camera request cancelled.", state: .cancelled)
        cameraTurnID = nil; camera.stop(); cameraOpen = false; cameraAttached = false; cameraCloudConsent = false
    }
    func approveAction(_ id: UUID) {
        guard !approving, !intelligence.isGenerating, intelligence.computerControlEnabledPreference,
              !intelligence.emergencyStopped, intelligence.autonomyProgress?.id == id,
              intelligence.autonomyProgress?.needsApproval == true,
              intelligence.autonomyConversationID == intelligence.activeConversationID else { return }
        let conversation = intelligence.activeConversationID
        approving = true; reconcileWake()
        approvalTask = Task { [weak self] in
            defer { self?.approving = false; self?.reconcileWake() }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            guard let self, !Task.isCancelled, self.intelligence.activeConversationID == conversation,
                  self.intelligence.autonomyProgress?.id == id, self.intelligence.autonomyProgress?.needsApproval == true,
                  self.intelligence.computerControlEnabledPreference, !self.intelligence.emergencyStopped,
                  !self.intelligence.isGenerating else { return }
            self.intelligence.sendMessage("Approve reviewed action", approvalID: id)
        }
    }
    private let voicePanel = AmbientVoicePanel()
    private var showVoicePanel = false
    private let wake = WakeListener()
    @Published var preferences = NativePreferenceStore().loadAmbient() {
        didSet {
            do {
                try preferenceStore.saveAmbient(preferences); preferenceSaveError = nil
            } catch { preferenceSaveError = "Ambient settings could not be saved." }
            if oldValue.wakeEnabled != preferences.wakeEnabled || oldValue.sensitivity != preferences.sensitivity || oldValue.clapGap != preferences.clapGap { wake.stop(); reconcileWake() }
            if oldValue.phoneSharing != preferences.phoneSharing { if preferences.phoneSharing && !suspended { battery.enable() } else { battery.stop() } }
            if oldValue.proactive != preferences.proactive { configureProactive() }
            if oldValue.cloudContextSpeech && !preferences.cloudContextSpeech { voice.stopSpeaking() }
        }
    }
    @Published private(set) var wakeStatus = "Double-clap disabled"
    @Published private(set) var loginStatus = ""
    @Published private(set) var contextualResponse = ""
    @Published private(set) var contextualBusy = false
    @Published private(set) var lastTopic: AmbientTopic?
    private var subscriptions: Set<AnyCancellable> = []
    private var lifecycle: [NSObjectProtocol] = []
    private var contextTask: Task<Void, Never>?
    private var proactiveTask: Task<Void, Never>?
    private var previouslyConnectedPhone = false
    private var previouslyAvailableProvider = false
    private var remindedEvents = Set<String>()
    private var startupTask: Task<Void, Never>?
    private var resumeTask: Task<Void, Never>?
    private var started = false
    private var suspended = false
    private var lastSpoken: UUID?
    private var requestRevision = UUID()
    private var timerTask: Task<Void, Never>?
    private var timerEnd: Date?
    private var searchTerm = ""
    private var lastBriefingDate: String { Calendar.current.startOfDay(for: .now).timeIntervalSince1970.description }

    init() {
        let saved = NativePreferenceStore()
        intelligence = ApplicationCore(configuration: saved.selectedConfiguration,
                                       savedLocalConfiguration: saved.localConfiguration)
        voice = VoiceCoordinator(configuration: saved.loadVoice())
        intelligence.performanceProfile = saved.performanceProfile
        intelligence.fastModel = saved.fastModel
    }

    func start() {
        guard !started else { return }; started = true
        DiagnosticLog.shared.record(.applicationStarted)
        voice.allowCloudSpeech = preferenceStore.cloudSpeechAllowed
        voice.beforeListening = { [weak self] in
            guard let self else { return }
            self.acceptsVoiceTranscript = true
            self.computerRequest?.cancel(); self.approvalTask?.cancel(); self.approving = false; self.switchingToTarget = false
            self.cancelContext(); self.intelligence.stopGeneration()
            self.wake.stop(); self.wakeStatus = "Wake microphone paused during speech"
        }
        voice.beforeSpeaking = { [weak self] in
            self?.wake.stop()
            self?.wakeStatus = "Wake microphone paused during playback"
        }
        intelligence.$lastError.compactMap { $0 }.sink { _ in
            DiagnosticLog.shared.record(.applicationError, .warning)
        }.store(in: &subscriptions)
        intelligence.nativeCommandHandler = { [weak self] text in self?.handle(text) ?? false }
        generatedWindows.refresh = { [weak self] document in self?.refreshDocument(document, float: true) }
        generatedWindows.details = { [weak self] topic in
            self?.openWorkspace(topic == .mail ? .mail : .calendar)
            NSApp.activate()
            NSApp.windows.first(where: { $0.title == "J.A.R.V.I.S." })?.makeKeyAndOrderFront(nil)
        }
        hud.refresh = { [weak self] topic in self?.present([topic], speak: false) }
        hud.openDetails = { [weak self] topic in
            self?.openWorkspace(topic == .mail ? .mail : .calendar)
            NSApp.activate()
            NSApp.windows.first(where: { $0.title == "J.A.R.V.I.S." })?.makeKeyAndOrderFront(nil)
        }

        intelligence.$autonomyProgress.compactMap { $0 }.sink { [weak self] progress in
            guard let self, let id = self.intelligence.autonomyMessageID else { return }
            if self.actionReviews.count >= 60 && self.actionReviews[id] == nil { self.actionReviews.removeAll() }
            self.actionReviews[id] = progress
        }.store(in: &subscriptions)
        intelligence.$autonomyProgress.map { $0?.needsApproval == true }.removeDuplicates().sink { [weak self] _ in
            Task { @MainActor in self?.reconcileWake() }
        }.store(in: &subscriptions)
        camera.$busy.removeDuplicates().dropFirst().sink { [weak self] busy in
            guard !busy else { return }
            Task { @MainActor in
                guard let self, let id = self.cameraTurnID, !self.camera.busy else { return }
                self.cameraTurnID = nil
                if let reply = self.camera.turns.last, reply.id != self.lastCameraReply {
                    self.updateTurn(id, response: reply.answer, state: .complete, image: reply.generated ? self.camera.drawing : nil)
                    if self.shouldSpeakReplies { self.voice.speak(reply.answer, permitCloudForUtterance: self.preferences.cloudContextSpeech) }
                } else {
                    self.updateTurn(id, response: self.camera.problem ?? "Camera request cancelled.", state: .failed)
                }
                self.voice.markProcessingComplete(); self.reconcileWake()
            }
        }.store(in: &subscriptions)
        voice.$status.map(\.phase).removeDuplicates().sink { [weak self] phase in
            Task { @MainActor in
                guard let self, self.voice.status.phase == phase else { return }
                if phase == .idle || phase == .error { self.voicePanel.hide(); self.showVoicePanel = false }
                else if self.showVoicePanel { self.voicePanel.show(voice: self.voice, cancel: { [weak self] in self?.stopAll() }) }
                self.reconcileWake()
            }
        }.store(in: &subscriptions)
        voice.$configuration.dropFirst().removeDuplicates().sink { [weak self] value in
            guard let self else { return }
            do { try self.preferenceStore.saveVoice(value); self.preferenceSaveError = nil }
            catch { self.preferenceSaveError = "Voice settings could not be saved." }
        }.store(in: &subscriptions)
        voice.$allowCloudSpeech.dropFirst().removeDuplicates().sink { [weak self] allowed in
            self?.preferenceStore.saveCloudSpeech(allowed)
        }.store(in: &subscriptions)
        intelligence.$localConfiguration.dropFirst().removeDuplicates().sink { [weak self] local in
            self?.preferenceStore.saveLocal(local)
        }.store(in: &subscriptions)
        intelligence.$configuration.dropFirst().removeDuplicates().sink { [weak self] selected in
            self?.preferenceStore.saveSelected(selected)
        }.store(in: &subscriptions)
        intelligence.$performanceProfile.dropFirst().removeDuplicates().sink { [weak self] profile in
            self?.preferenceStore.savePerformance(profile)
        }.store(in: &subscriptions)
        intelligence.$fastModel.dropFirst().removeDuplicates().sink { [weak self] model in
            self?.preferenceStore.saveFastModel(model)
        }.store(in: &subscriptions)
        intelligence.$isGenerating.removeDuplicates().dropFirst().sink { [weak self] generating in
            Task { @MainActor in self?.generationChanged(generating) }
        }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: .jarvisVoiceTranscriptReady)
            .compactMap { $0.userInfo?["transcript"] as? String }
            .sink { [weak self] text in Task { @MainActor in self?.receiveVoiceTranscript(text) } }.store(in: &subscriptions)
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            lifecycle.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.suspend() } })
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            lifecycle.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.resume() } })
        }
        if preferences.phoneSharing { battery.enable() }
        updateLoginStatus(); reconcileWake(); configureProactive()
        updater.beforeRestart = { [weak self] in
            guard let self else { return }
            self.stopAll()
            await self.intelligence.flushMemoryWrites()
        }
        workspace.remoteVoiceURL = { [weak self] in self?.remoteBridge.voiceURL }
        remoteBridge.restore()
        mobileBridge.restore()
        dashboard.restore(runtime: self)
        updater.startAutomaticChecks()
        startupTask = Task { [weak self] in
            guard let self else { return }
            await intelligence.initializeMemory()
            await intelligence.refreshAvailability()
            guard !Task.isCancelled else { return }
            await appState.refreshSystemMetrics()
            maybeMorningBriefing()
        }
    }
    func shutdown() {
        DiagnosticLog.shared.record(.applicationStopped)
        updater.stopAutomaticChecks()
        remoteBridge.stop()
        mobileBridge.stop()
        suspend(); timerTask?.cancel(); startupTask?.cancel(); subscriptions.removeAll()
        lifecycle.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }; lifecycle.removeAll()
        started = false
    }
    private func suspend() {
        guard !suspended else { return }
        DiagnosticLog.shared.record(.applicationSuspended)
        suspended = true; proactiveTask?.cancel(); proactiveTask = nil; voicePanel.hide(); showVoicePanel = false; wake.stop(); resumeTask?.cancel(); battery.stop(); hud.dismissAll(); cancelContext()
        cancelSessionWork(); voice.stopSpeaking(); intelligence.stopGeneration()
        Task { await voice.cancelListening(); await intelligence.emergencyStopComputerControl(); await intelligence.flushMemoryWrites() }
        wakeStatus = "Suspended"
    }
    private func resume() {
        guard started, suspended else { return }; suspended = false
        DiagnosticLog.shared.record(.applicationResumed)
        if preferences.phoneSharing { battery.enable() }
        reconcileWake(); configureProactive()
        Task { await intelligence.refreshAvailability() }
    }
    func enableClap(_ enable: Bool) {
        guard enable else { preferences.wakeEnabled = false; return }
        Task {
            await voice.refreshMicrophonePermission()
            guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { wakeStatus = "Microphone permission required"; return }
            preferences.wakeEnabled = true
            reconcileWake()
        }
    }
    private var capturingVoice: Bool {
        [.requestingMicrophone, .listening, .transcribing].contains(voice.status.phase)
    }

    private var continuousVoiceBusy: Bool {
        voiceSubmissionPending || intelligence.isGenerating || contextualBusy || camera.busy ||
        approving || switchingToTarget || intelligence.autonomyProgress?.needsApproval == true
    }

    private func reconcileWake() {
        resumeTask?.cancel(); resumeTask = nil
        if continuousVoiceActive {
            wake.stop()
            // A hardware/recognition/playback error requires an explicit restart.
            if voice.status.phase == .error {
                continuousVoiceActive = false; acceptsVoiceTranscript = false
                wakeStatus = "Continuous voice paused — tap to retry"
                return
            }
            if continuousVoiceBusy && capturingVoice && !voiceSubmissionPending {
                acceptsVoiceTranscript = false
                Task { [weak self] in
                    guard let self, self.continuousVoiceActive, self.continuousVoiceBusy, self.capturingVoice else { return }
                    await self.voice.cancelListening()
                }
            }
            guard ContinuousVoicePolicy.canRearm(active: started && continuousVoiceActive,
                suspended: suspended, phase: voice.status.phase, busy: continuousVoiceBusy) else {
                wakeStatus = continuousVoiceBusy ? "Continuous voice paused · working or awaiting review" : "Continuous voice active · " + voice.status.phase.rawValue.capitalized
                return
            }
            wakeStatus = "Continuous voice · ready"
            resumeTask = Task { [weak self] in
                // Let audio playback fully settle before opening the input.
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                guard let self, ContinuousVoicePolicy.canRearm(active: self.started && self.continuousVoiceActive,
                    suspended: self.suspended, phase: self.voice.status.phase, busy: self.continuousVoiceBusy) else { return }
                // Phase changes must not cancel an in-progress microphone startup.
                self.resumeTask = nil
                self.showVoicePanel = !NSApp.isActive
                await self.voice.beginListening(continuous: true)
                // A cancelled recognizer may still be unwinding. Try again only
                // while the same explicit session remains idle and eligible.
                if self.continuousVoiceActive && self.voice.status.phase == .idle { self.reconcileWake() }
            }
            return
        }
        guard started, !suspended, preferences.wakeEnabled else {
            wake.stop(); wakeStatus = suspended ? "Suspended" : "Double-clap disabled"; return
        }
        guard [.idle, .error].contains(voice.status.phase), !intelligence.isGenerating, !contextualBusy, !camera.busy, !approving, !switchingToTarget else {
            wake.stop(); wakeStatus = "Wake microphone paused"; return
        }
        if wake.running { wakeStatus = "Listening locally for double-clap"; return }
        resumeTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(550)) } catch { return }
            guard let self, self.preferences.wakeEnabled, !self.suspended, [.idle, .error].contains(self.voice.status.phase),
                  !self.contextualBusy, !self.intelligence.isGenerating, !self.camera.busy, !self.approving, !self.switchingToTarget else { return }
            do {
                try self.wake.start(sensitivity: self.preferences.sensitivity, gap: self.preferences.clapGap) { [weak self] in
                    guard let self, self.wake.running else { return }
                    self.listen()
                }
                self.wakeStatus = "Listening locally for double-clap"
            } catch { self.wakeStatus = error.localizedDescription }
        }
    }
    func toggleContinuousVoice() {
        if continuousVoiceActive { stopContinuousVoice() }
        else { startContinuousVoice() }
    }

    private func startContinuousVoice() {
        guard started, !suspended, !continuousVoiceActive else { return }
        prefersContinuousVoice = true
        continuousVoiceActive = true
        wake.stop(); resumeTask?.cancel()
        // Switching from a single-turn capture discards that recording before
        // opening the continuous session. No transcript can escape this switch.
        if capturingVoice {
            acceptsVoiceTranscript = false
            Task { [weak self] in
                guard let self, self.continuousVoiceActive else { return }
                await self.voice.cancelListening()
                self.reconcileWake()
            }
        } else if voice.status.phase == .error && !continuousVoiceBusy {
            Task { [weak self] in
                guard let self, self.continuousVoiceActive, !self.suspended, !self.continuousVoiceBusy else { return }
                self.showVoicePanel = !NSApp.isActive
                await self.voice.beginListening(continuous: true)
            }
        } else { reconcileWake() }
    }

    private func stopContinuousVoice() {
        continuousVoiceActive = false; acceptsVoiceTranscript = false
        resumeTask?.cancel(); resumeTask = nil
        voiceSubmissionTask?.cancel(); voiceSubmissionTask = nil; voiceSubmissionPending = false
        voice.stopSpeaking()
        Task { [weak self] in
            guard let self else { return }
            await self.voice.cancelListening()
            self.reconcileWake()
        }
    }

    /// Shared by the orb, header and composer. A second press in continuous
    /// mode ends the session, not just the current utterance.
    func pressVoiceButton() {
        if continuousVoiceActive { stopContinuousVoice(); return }
        if voice.status.phase == .listening {
            Task { [weak self] in
                guard let self, let transcript = await self.voice.endListeningAndTranscribe() else { return }
                self.receiveVoiceTranscript(transcript)
            }
        } else { listen() }
    }

    func listen() {
        if prefersContinuousVoice || continuousVoiceActive { startContinuousVoice(); return }
        guard !suspended, ![.listening, .requestingMicrophone, .transcribing].contains(voice.status.phase) else { return }
        wake.stop(); cancelContext(); intelligence.stopGeneration(); showVoicePanel = !NSApp.isActive
        Task { await voice.beginListening() }
    }
    func receiveVoiceTranscript(_ text: String) {
        guard acceptsVoiceTranscript, voice.status.phase == .processing, voice.status.lastTranscript == text else { return }
        acceptsVoiceTranscript = false
        submit(text)
    }

    func submit(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let voiceCommand = text.lowercased().trimmingCharacters(in: .punctuationCharacters)
        if ["stop talking", "end conversation", "stop listening", "stop continuous voice"].contains(voiceCommand),
           continuousVoiceActive { stopContinuousVoice(); return }
        if ["stop", "cancel", "emergency stop"].contains(voiceCommand) { stopAll(); return }
        guard !approving, !switchingToTarget, !camera.busy else {
            voice.markProcessingComplete(); reconcileWake(); return
        }
        // Typing while the continuous mic is open must release the input before
        // the model responds; cancel recognition instead of dispatching two turns.
        if capturingVoice {
            guard !voiceSubmissionPending else { return }
            acceptsVoiceTranscript = false; voiceSubmissionPending = true; resumeTask?.cancel()
            voiceSubmissionTask = Task { [weak self] in
                guard let self else { return }
                await self.voice.cancelListening()
                guard !Task.isCancelled, !self.suspended else { return }
                self.voiceSubmissionPending = false; self.voiceSubmissionTask = nil
                self.submit(text); self.reconcileWake()
            }
            return
        }
        if deckTransientPanelVisible && !contextualBusy && !intelligence.isGenerating && intelligence.autonomyProgress?.needsApproval != true {
            let lower = text.lowercased()
            if ["close it", "close that", "close card", "dismiss panel", "close panel"].contains(lower) {
                deckDismissRevision &+= 1; voice.markProcessingComplete(); return
            }
            if ["pin it", "pin that", "pin panel", "pin this"].contains(lower) {
                deckPinRevision &+= 1; voice.markProcessingComplete(); return
            }
        }
        submissionRevision &+= 1
        cancelContext(); contextualResponse = ""; voice.stopSpeaking()
        if ["share screen", "open live view", "start screen sharing"].contains(text.lowercased()) {
            screenOpen = true
            updateTurn(beginTurn(text), response: "Choose the screen or window to share in the attachment.", state: .complete)
            voice.markProcessingComplete(); return
        }
        if ["open camera", "show camera", "start camera"].contains(text.lowercased()) {
            cameraOpen = true
            let id = beginTurn(text)
            updateTurn(id, response: "Choose a camera and start it to attach a visual question.", state: .complete)
            voice.markProcessingComplete(); return
        }
        // An explicit owner call remains local even if a camera attachment is open.
        if WorkspaceIntent.parse(text, hasPanel: false) == .callOwner, handle(text) { return }
        if cameraAttached {
            let id = beginTurn(text); cameraTurnID = id; lastCameraReply = camera.turns.last?.id
            camera.submit(text, route: VisionRoute(intelligence.configuration, allowRemote: cameraCloudConsent)); reconcileWake()
            if !camera.busy {
                updateTurn(id, response: camera.problem ?? "Capture a camera image first.", state: .failed)
                cameraTurnID = nil; voice.markProcessingComplete()
            }
            return
        }
        let lower = text.lowercased()
        if !HUDRequestIntent.explicitlyVisual(text), ["draw ", "sketch ", "illustrate ", "generate an image of ", "create an image of "].contains(where: { lower.hasPrefix($0) }) {
            draw(text); return
        }
        if handle(text) { return }
        let intent = IntentClassifier.classify(text).intent
        if intent == .computerControl || intent == .screenObservation {
            let conversation = intelligence.activeConversationID
            let preview = computerPreview || !intelligence.computerControlEnabledPreference
            switchingToTarget = true; reconcileWake()
            computerRequest = Task { [weak self] in
                defer { self?.switchingToTarget = false; self?.reconcileWake() }
                if intent == .screenObservation || ["click ", "press "].contains(where: { lower.hasPrefix($0) }) {
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                }
                guard let self, !Task.isCancelled, conversation == self.intelligence.activeConversationID,
                      !self.intelligence.emergencyStopped else { return }
                self.intelligence.sendMessage(text, computerPreview: preview)
            }
            return
        }
        intelligence.sendMessage(text)
    }
    func stopAll() {
        cancelSessionWork(); intelligence.stopGeneration(); voice.stopSpeaking(); hud.dismissAll(); voicePanel.hide(); showVoicePanel = false
        Task { await voice.cancelListening(); await intelligence.emergencyStopComputerControl() }
    }
    private func generationChanged(_ generating: Bool) {
        guard intelligence.isGenerating == generating else { return }
        if generating {
            cancelContext(); contextualResponse = ""; voice.stopSpeaking(); reconcileWake(); return
        }
        voice.markProcessingComplete()
        guard !contextualBusy, !camera.busy, shouldSpeakReplies, intelligence.autonomyProgress?.needsApproval != true,
              let message = intelligence.activeConversation?.messages.last, message.role == .assistant, message.status == .complete,
              message.id != lastSpoken, !message.content.isEmpty, [.idle, .error, .processing].contains(voice.status.phase) else { reconcileWake(); return }
        lastSpoken = message.id
        voice.speak(message.content); reconcileWake()
        if preferences.proactiveTask, let progress = intelligence.autonomyProgress, progress.phase == .completed {
            notify(.init(topic: .task, subtitle: "Completed", speech: progress.statusMessage))
        }
    }
    private func cancelContext() {
        if let id = contextTurnID { updateTurn(id, response: "Cancelled.", state: .cancelled) }
        contextTurnID = nil
        requestRevision = UUID(); contextTask?.cancel(); contextTask = nil; contextualBusy = false
    }

    private func draw(_ request: String) {
        cancelContext(); intelligence.stopGeneration(); voice.stopSpeaking(); voice.markProcessingComplete()
        let id = beginTurn(request)
        contextTurnID = id; contextualBusy = true
        let token = requestRevision
        updateTurn(id, response: "Generating locally…", state: .running)
        reconcileWake()
        contextTask = Task { [weak self] in
            do {
                let result = try await LocalDiffusion().renderText(prompt: request)
                guard let self, !Task.isCancelled, self.requestRevision == token else { return }
                self.updateTurn(id, response: "Here is the generated image.", state: .complete, image: result)
                self.contextTurnID = nil; self.contextTask = nil; self.contextualBusy = false
                if self.shouldSpeakReplies { self.voice.speak("The image is ready.") }
                self.reconcileWake()
            } catch {
                guard let self, !Task.isCancelled, self.requestRevision == token else { return }
                self.updateTurn(id, response: error.localizedDescription, state: .failed)
                self.contextTurnID = nil; self.contextTask = nil; self.contextualBusy = false
                self.reconcileWake()
            }
        }
    }

    private func handle(_ text: String) -> Bool {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if ["stop", "cancel", "emergency stop"].contains(lower) { stopAll(); return true }
        if lower == "cancel timer" || lower == "stop timer" {
            timerTask?.cancel(); timerEnd = nil; hud.dismiss(.timer); updateTurn(beginTurn(text), response: "Timer cancelled.", state: .complete); voice.markProcessingComplete(); return true
        }
        if let seconds = Self.timerSeconds(lower) {
            timerTask?.cancel(); timerEnd = Date().addingTimeInterval(Double(seconds))
            timerTask = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
                guard let self else { return }
                self.timerEnd = nil
                if !self.suspended {
                    let card = HUDPresentation(topic: .timer, subtitle: "Finished", speech: "Your timer is finished.")
                    let turn = self.beginTurn("Timer")
                    self.updateTurn(turn, response: card.speech, state: .complete, cards: [card])
                    if let doc = DynamicHUDDocument.fallback(request: "Timer finished", cards: [card]) {
                        self.updateTurn(turn, response: card.speech, state: .complete, document: doc)
                        if !self.mainWindowVisible || self.floatCards { self.generatedWindows.present(doc) }
                    }
                    if self.shouldSpeakReplies && !self.intelligence.isGenerating && !self.contextualBusy && self.voice.status.phase == .idle &&
                        !QuietHours(start: self.preferences.quietStart, end: self.preferences.quietEnd).contains(hour: Calendar.current.component(.hour, from: .now)) {
                        self.voice.speak(card.speech, permitCloudForUtterance: false)
                    }
                }
            }
            present([.timer], speak: shouldSpeakReplies, request: text); return true
        }
        for prefix in ["find file ", "find a file named ", "find files named ", "search my documents for "] where lower.hasPrefix(prefix) {
            let term = text.trimmingCharacters(in: .whitespacesAndNewlines).dropFirst(prefix.count).trimmingCharacters(in: .whitespacesAndNewlines)
            if !term.isEmpty && term.count <= 100 { searchTerm = term; present([.files], speak: shouldSpeakReplies, request: text); return true }
        }
        if WorkspaceIntent.parse(text, hasPanel: false) == .callOwner {
            cancelContext(); intelligence.stopGeneration(); voice.markProcessingComplete()
            let turn = beginTurn(text), token = requestRevision
            contextTurnID = turn; contextualBusy = true
            updateTurn(turn, response: "Checking your phone calling connection…", state: .running)
            reconcileWake()
            contextTask = Task { [weak self] in
                guard let self else { return }
                let result = await self.workspace.requestCall()
                guard !Task.isCancelled, self.requestRevision == token else { return }
                self.updateTurn(turn, response: result.message, state: result.success ? .complete : .failed)
                self.contextTurnID = nil; self.contextTask = nil; self.contextualBusy = false
                if self.shouldSpeakReplies { self.voice.speak(result.message, permitCloudForUtterance: false) }
                self.reconcileWake()
            }
            return true
        }
        if lower.hasPrefix("open "), let intent = WorkspaceIntent.parse(text, hasPanel: false), case .show(let kind) = intent {
            openWorkspace(kind)
            updateTurn(beginTurn(text), response: kind == .mail ? "Here’s your inbox. Connect Gmail or enable Apple Mail if no messages appear." : "Here’s your calendar. Allow calendar access if prompted.", state: .complete, workspace: kind)
            voice.markProcessingComplete(); return true
        }
        if let latest = latestDocumentTurn, let doc = latest.document {
            if ["refresh this", "refresh that", "refresh card", "refresh panel", "update it"].contains(lower) {
                refreshDocument(doc, float: false); return true
            }
            if ["make it bigger", "expand that", "expand it", "make that panel bigger"].contains(lower) {
                generatedWindows.expand(doc); updateTurn(beginTurn(text), response: "Expanded the generated desktop panel.", state: .complete)
                voice.markProcessingComplete(); return true
            }
            if ["pin it", "pin that", "pin panel", "pin this"].contains(lower) {
                generatedWindows.pin(doc); updateTurn(beginTurn(text), response: "Pinned the generated panel.", state: .complete)
                voice.markProcessingComplete(); return true
            }
            if ["close it", "close that", "close card", "dismiss panel", "close panel"].contains(lower) {
                generatedWindows.dismiss(doc); voice.markProcessingComplete(); return true
            }
            if HUDRequestIntent.revision(text) {
                if doc.sourceBound {
                    designPanel(request: text, cards: latest.cards, previous: doc, speak: shouldSpeakReplies,
                                forceFloat: HUDRequestIntent.requestsFloating(text), replacing: doc.id)
                } else { designPanel(request: text, cards: [], previous: doc, speak: shouldSpeakReplies,
                                     forceFloat: HUDRequestIntent.requestsFloating(text), replacing: doc.id) }
                return true
            }
            if ["summarize that", "tell me more", "anything important", "what did that email say"].contains(lower),
               doc.sourceTopics.contains(.mail) {
                designPanel(request: text, cards: latest.cards, previous: doc, speak: shouldSpeakReplies)
                return true
            }
        }
        let topics = HUDRequestIntent.contextTopics(text)
        if !topics.isEmpty { present(topics, speak: shouldSpeakReplies, request: text); return true }
        if HUDRequestIntent.explicitlyVisual(text) {
            if HUDRequestIntent.needsUnconnectedPersonalData(text) {
                updateTurn(beginTurn(text), response: "I don't have an authorized data source for that information. I can design a panel from data you provide, but I won't invent your personal information.", state: .failed)
                voice.markProcessingComplete(); return true
            }
            designPanel(request: text, cards: [], speak: shouldSpeakReplies, forceFloat: HUDRequestIntent.requestsFloating(text))
            return true
        }
        if let lastTopic {
            if ["refresh this", "refresh that", "refresh card", "update it"].contains(lower) {
                present([lastTopic], speak: shouldSpeakReplies, request: text); return true
            }
            if ["make it bigger", "expand that", "expand it", "make that panel bigger"].contains(lower) {
                if let card = toolTurns.last(where: { $0.conversationID == intelligence.activeConversationID && $0.cards.contains(where: { $0.topic == lastTopic }) })?.cards.first(where: { $0.topic == lastTopic }) {
                    hud.present(card); hud.toggleExpand(lastTopic)
                    updateTurn(beginTurn(text), response: "Opened the expanded desktop card.", state: .complete)
                }
                voice.markProcessingComplete(); return true
            }
            if ["pin it", "pin that", "pin panel"].contains(lower) {
                if let card = toolTurns.last(where: { $0.conversationID == intelligence.activeConversationID && $0.cards.contains(where: { $0.topic == lastTopic }) })?.cards.first(where: { $0.topic == lastTopic }) {
                    hud.present(card); hud.togglePin(lastTopic)
                    updateTurn(beginTurn(text), response: "Toggled the desktop card pin.", state: .complete)
                }
                voice.markProcessingComplete(); return true
            }
            if ["close it", "close that", "close card", "dismiss panel"].contains(lower) { hud.dismiss(lastTopic); self.lastTopic = nil; voice.markProcessingComplete(); return true }
            if ["open details", "show details", "open the inbox"].contains(lower), [.mail, .calendar].contains(lastTopic) {
                openWorkspace(lastTopic == .mail ? .mail : .calendar); updateTurn(beginTurn(text), response: "Opened details in this chat.", state: .complete, workspace: workspace.embeddedKind); voice.markProcessingComplete(); return true
            }
            if ["anything important", "summarize that", "tell me more"].contains(lower), lastTopic == .mail {
                present([.mail], speak: shouldSpeakReplies, request: text); return true
            }
        }
        cancelContext(); contextualResponse = ""
        if workspace.handle(text, voice: voice) {
            let kind = workspace.embeddedKind
            let response = kind.map { _ in "Updated the linked workspace below." } ?? "Requested workspace action. Check any confirmation or connection prompt."
            updateTurn(beginTurn(text), response: response, state: .complete, workspace: kind)
            return true
        }
        return false
    }
    private static func timerSeconds(_ text: String) -> Int? {
        let pattern = #"^(?:set|start) (?:a )?timer (?:for )?(\d{1,4}) (seconds?|minutes?|hours?)$"#
        guard let match = text.range(of: pattern, options: .regularExpression) else { return nil }
        let parts = text[match].split(separator: " ")
        guard parts.count >= 2, let n = Int(parts[parts.count - 2]), n > 0, let unit = parts.last else { return nil }
        let seconds = n * (unit.hasPrefix("hour") ? 3600 : unit.hasPrefix("minute") ? 60 : 1)
        return seconds <= 86_400 ? seconds : nil
    }
    func refreshDocument(_ document: DynamicHUDDocument, float: Bool = false) {
        if document.sourceBound {
            present(document.sourceTopics, speak: false, request: document.request, previous: document, forceFloat: float, replacing: document.id)
        } else {
            designPanel(request: document.request, cards: [], previous: document, speak: false, forceFloat: float, replacing: document.id)
        }
    }

    func present(_ topics: [AmbientTopic], speak: Bool, request: String? = nil, previous: DynamicHUDDocument? = nil,
                 forceFloat: Bool = false, replacing: UUID? = nil) {
        cancelContext(); intelligence.stopGeneration(); voice.stopSpeaking(); voice.markProcessingComplete()
        let token = requestRevision
        let prompt = request ?? "Show " + topics.map(\.title).joined(separator: " and ")
        let turn = beginTurn(prompt)
        contextTurnID = turn
        updateTurn(turn, response: "Retrieving authorized context…", state: .running)
        contextualBusy = true; contextualResponse = "Retrieving authorized context…"; reconcileWake()
        contextTask = Task { [weak self] in
            guard let self else { return }
            var cards: [HUDPresentation] = []
            var ordered = topics
            if ordered.contains(.briefing) && previous == nil {
                ordered = [.briefing]
                if preferences.briefingCalendar { ordered.append(.calendar) }
                if preferences.briefingMail { ordered.append(.mail) }
                if preferences.briefingPhone { ordered.append(.phoneBattery) }
                if preferences.briefingWeather { ordered.append(.weather) }
            }
            var seen = Set<AmbientTopic>()
            for topic in ordered.filter({ seen.insert($0).inserted }).prefix(8) {
                let card = await self.retrieve(topic, request: previous?.sourceRequest ?? prompt)
                guard !Task.isCancelled, requestRevision == token else { return }
                cards.append(card.valid ? card : .unavailable(topic, "Invalid contextual result."))
                lastTopic = topic
            }
            await self.finishDesign(request: prompt, cards: cards, previous: previous, turn: turn, token: token,
                                    speak: speak, forceFloat: forceFloat || HUDRequestIntent.requestsFloating(prompt), replacing: replacing)
        }
    }

    private func designPanel(request: String, cards: [HUDPresentation], previous: DynamicHUDDocument? = nil, speak: Bool,
                             forceFloat: Bool = false, replacing: UUID? = nil) {
        cancelContext(); intelligence.stopGeneration(); voice.stopSpeaking(); voice.markProcessingComplete()
        let token = requestRevision
        let turn = beginTurn(request); contextTurnID = turn; contextualBusy = true
        updateTurn(turn, response: "Designing your panel…", state: .running)
        reconcileWake()
        contextTask = Task { [weak self] in
            await self?.finishDesign(request: request, cards: cards, previous: previous, turn: turn, token: token,
                                     speak: speak, forceFloat: forceFloat, replacing: replacing)
        }
    }

    private func finishDesign(request: String, cards: [HUDPresentation], previous: DynamicHUDDocument?, turn: UUID,
                              token: UUID, speak: Bool, forceFloat: Bool, replacing: UUID?) async {
        guard !Task.isCancelled, requestRevision == token else { return }
        if !cards.isEmpty, cards.allSatisfy(\.unavailable), !forceFloat, !HUDRequestIntent.explicitlyVisual(request), previous == nil {
            let reply = cards.map(\.speech).joined(separator: "\n")
            contextualResponse = reply
            updateTurn(turn, response: reply, state: .complete, cards: [])
            if speak { voice.speak(reply, permitCloudForUtterance: false) }
            contextTurnID = nil; contextualBusy = false; contextTask = nil; reconcileWake()
            return
        }
        updateTurn(turn, response: "AI is designing your panel…", state: .running)
        var document: DynamicHUDDocument?
        var failure: String?
        if generatedHUDEnabled || cards.isEmpty {
            do {
                document = try await DynamicHUDDesigner.compose(request: request, cards: cards, previous: previous,
                    configuration: cards.isEmpty ? intelligence.configuration : intelligence.localConfiguration)
            } catch { failure = error.localizedDescription }
        } else { failure = "AI design for connected data is disabled in settings." }
        guard !Task.isCancelled, requestRevision == token else { return }
        if document == nil && !cards.isEmpty { document = DynamicHUDDocument.fallback(request: request, cards: cards, sourceRequest: previous?.sourceRequest) }
        if let document {
            contextualResponse = document.speech
            let reply = document.modelGenerated ? document.speech : document.speech + "\n\n" + (failure ?? "AI design unavailable; displaying source-only fallback.")
            updateTurn(turn, response: reply, state: .complete, cards: cards, document: document)
            if forceFloat || floatCards || !NSApp.isActive || replacing.map({ generatedWindows.contains($0) }) == true {
                generatedWindows.present(document, replacing: replacing)
            }
            if speak { voice.speak(document.speech, permitCloudForUtterance: cards.isEmpty || preferences.cloudContextSpeech) }
        } else {
            let reply = failure ?? "No valid presentation was generated."
            contextualResponse = reply
            updateTurn(turn, response: reply, state: .failed, cards: cards)
        }
        contextTurnID = nil; contextualBusy = false; contextTask = nil
        reconcileWake()
    }
    private func retrieve(_ topic: AmbientTopic, request: String) async -> HUDPresentation {
        do {
            switch topic {
            case .system:
                await appState.refreshSystemMetrics()
                if appState.systemMetrics?.cpuUsageFraction == nil { try await Task.sleep(for: .milliseconds(350)); await appState.refreshSystemMetrics() }
                var samples: [HUDTimeSample] = []
                if HUDRequestIntent.explicitlyVisual(request) || request.lowercased().contains("system monitor") {
                    // Collect actual samples only while requested; no permanent polling.
                    for index in 0..<5 {
                        if index > 0 { try await Task.sleep(for: .seconds(1)); await appState.refreshSystemMetrics() }
                        try Task.checkCancellation()
                        if let metrics = appState.systemMetrics {
                            if let cpu = metrics.cpuUsageFraction { samples.append(.init(series: "CPU usage", observedAt: metrics.sampledAt, fraction: cpu)) }
                            if let ram = metrics.memoryUsageFraction { samples.append(.init(series: "Memory usage", observedAt: metrics.sampledAt, fraction: ram)) }
                        }
                    }
                }
                guard let metrics = appState.systemMetrics else { return .unavailable(topic, appState.systemMetricsError ?? "Waiting for system metrics.") }
                return AmbientData.metrics(metrics, samples: samples)
            case .phoneBattery:
                return battery.presentation()
            case .mail:
                let rows = try await workspace.recentMailRows()
                let summary = preferences.localEmailSummary ? await AmbientData.summarizeLocally(rows, configuration: intelligence.localConfiguration, question: request) : nil
                return AmbientData.mail(rows, localSummary: summary)
            case .calendar:
                let scope = CalendarQuery.resolve(request)
                return AmbientData.calendar(try await workspace.calendarRows(scope: scope), scope: scope)
            case .weather:
                guard preferences.weatherEnabled, let latitude = Double(preferences.latitude), let longitude = Double(preferences.longitude) else {
                    return .unavailable(topic, "Enable weather and configure coordinates in Ambient settings.")
                }
                return try await AmbientData.weather(latitude: latitude, longitude: longitude, label: preferences.weatherLabel)
            case .music:
                guard preferences.musicEnabled else { return .unavailable(topic, "Enable read-only Apple Music access in Ambient settings.") }
                return try await AmbientData.music()
            case .identity:
                let screen = CGPreflightScreenCaptureAccess() ? "Allowed" : "Not granted"
                let accessibility = AXIsProcessTrusted() ? "Allowed" : "Not granted"
                let microphone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized ? "Allowed" : "Not granted"
                let provider = intelligence.backendStatus.isConnected ? "Connected" : intelligence.backendStatus.detail
                let device = battery.current == nil ? "No current report" : "Authenticated"
                return .init(topic: topic, subtitle: Host.current().localizedName ?? "This Mac",
                    speech: "I'm J.A.R.V.I.S., your Mac assistant. \(intelligence.configuration.providerName) is \(provider.lowercased()). Microphone: \(microphone). Accessibility: \(accessibility). Screen recording: \(screen). Phone: \(device).",
                    metrics: [.init("AI", intelligence.configuration.providerName + " · " + provider), .init("Voice", voice.configuration.primaryTTS.displayName),
                              .init("Microphone", microphone), .init("Screen recording", screen), .init("Accessibility", accessibility), .init("Phone", device),
                              .init("macOS", ProcessInfo.processInfo.operatingSystemVersionString), .init("CPU cores", String(ProcessInfo.processInfo.processorCount))],
                    entries: [.init(id: "capabilities", title: "Available tools", subtitle: "Mail, Calendar, contextual HUD, local AI and verified desktop actions", detail: "Execution requires enablement and may require approval. Screen access and phone data depend on actual permissions and pairing."), .init(id: "foreground", title: "Frontmost app", subtitle: NSWorkspace.shared.frontmostApplication?.localizedName ?? "Unknown")])
            case .task:
                let status = intelligence.autonomyProgress?.statusMessage ?? intelligence.assistantState.displayName
                let error = intelligence.lastError ?? voice.status.lastError
                return .init(topic: topic, subtitle: voice.status.phase.rawValue.capitalized, speech: error ?? status,
                    metrics: [.init("Assistant", intelligence.assistantState.displayName), .init("Voice", voice.status.phase.rawValue.capitalized)],
                    entries: [.init(id: "task", title: String(status.prefix(400)), subtitle: error == nil ? "Observed state" : "Last error", detail: String((error ?? "").prefix(3000)))])
            case .files:
                guard !searchTerm.isEmpty else { return .unavailable(topic, "Say find file followed by its name. Searches are limited to Documents.") }
                return try await AmbientData.findFiles(named: searchTerm)
            case .timer:
                guard let timerEnd else { return .init(topic: topic, subtitle: "No active timer", speech: "No timer is running.") }
                let seconds = max(0, Int(ceil(timerEnd.timeIntervalSinceNow)))
                let remaining = String(format: "%02d:%02d:%02d", seconds / 3600, (seconds / 60) % 60, seconds % 60)
                return .init(topic: topic, subtitle: "Ends " + timerEnd.formatted(date: .omitted, time: .shortened),
                             speech: "Timer has \(seconds) seconds remaining.", metrics: [.init("Remaining", remaining)])
            case .briefing:
                let date = Date().formatted(date: .complete, time: .omitted)
                return .init(topic: topic, subtitle: date, speech: "Good morning. Today is \(date).", entries: [])
            }
        } catch { return .unavailable(topic, error.localizedDescription) }
    }
    private var mainWindowVisible: Bool {
        NSApp.isActive && NSApp.windows.contains { $0.title == "J.A.R.V.I.S." && $0.isVisible && !$0.isMiniaturized }
    }

    private func notify(_ card: HUDPresentation) {
        guard preferences.proactive, !suspended, !contextualBusy, !intelligence.isGenerating,
              !QuietHours(start: preferences.quietStart, end: preferences.quietEnd).contains(hour: Calendar.current.component(.hour, from: .now)) else { return }
        // Notifications remain silent and do not send personal data to a model.
        if let doc = DynamicHUDDocument.fallback(request: card.topic.title, cards: [card]) {
            if mainWindowVisible && !floatCards {
                let turn = beginTurn(card.topic.title)
                updateTurn(turn, response: card.speech, state: .complete, cards: [card], document: doc)
            } else { generatedWindows.present(doc) }
        }
    }
    private func configureProactive() {
        proactiveTask?.cancel(); proactiveTask = nil
        guard started, preferences.proactive, !suspended else { return }
        previouslyConnectedPhone = battery.current != nil
        previouslyAvailableProvider = intelligence.backendStatus.isConnected
        proactiveTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                guard let self, !self.suspended, self.preferences.proactive else { return }
                let phone = self.battery.current != nil
                if self.preferences.proactiveDevice && self.previouslyConnectedPhone && !phone {
                    self.notify(.unavailable(.phoneBattery, "The paired phone stopped reporting battery status."))
                }
                self.previouslyConnectedPhone = phone
                if self.preferences.proactiveProvider && !self.intelligence.isGenerating {
                    await self.intelligence.refreshAvailability()
                    let available = self.intelligence.backendStatus.isConnected
                    if self.previouslyAvailableProvider && !available {
                        self.notify(.unavailable(.identity, "The configured AI provider is no longer reachable."))
                    }
                    self.previouslyAvailableProvider = available
                }
                if self.preferences.proactiveCalendar && EKEventStore.authorizationStatus(for: .event) == .fullAccess,
                   !QuietHours(start: self.preferences.quietStart, end: self.preferences.quietEnd).contains(hour: Calendar.current.component(.hour, from: .now)),
                   let rows = try? await self.workspace.calendarRows(), !Task.isCancelled {
                    let now = Date()
                    for row in rows where row.date.map({ (0...900).contains($0.timeIntervalSince(now)) }) == true {
                        guard !self.remindedEvents.contains(row.id) else { continue }
                        self.remindedEvents.insert(row.id)
                        self.notify(.init(topic: .calendar, subtitle: "Upcoming in 15 minutes", speech: String(row.title.prefix(350)), entries: [.init(id: row.id, title: String(row.title.prefix(400)), subtitle: String(row.subtitle.prefix(600)))]))
                        break
                    }
                    if self.remindedEvents.count > 200 { self.remindedEvents.removeAll() }
                }
            }
        }
    }
    private func maybeMorningBriefing() {
        guard preferences.morningBriefing, !suspended, !QuietHours(start: preferences.quietStart, end: preferences.quietEnd).contains(hour: Calendar.current.component(.hour, from: .now)),
              UserDefaults.standard.string(forKey: "jarvis.ambient.lastBriefingDate") != lastBriefingDate else { return }
        UserDefaults.standard.set(lastBriefingDate, forKey: "jarvis.ambient.lastBriefingDate")
        present([.briefing], speak: preferences.spokenBriefing)
    }
    func setLogin(_ enabled: Bool) {
        do { if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }; updateLoginStatus() }
        catch { loginStatus = error.localizedDescription }
    }
    func updateLoginStatus() {
        switch SMAppService.mainApp.status {
        case .enabled: loginStatus = "Enabled"
        case .requiresApproval: loginStatus = "Approve in System Settings → Login Items"
        case .notRegistered: loginStatus = "Disabled"
        case .notFound: loginStatus = "Package JARVIS as an app first"
        @unknown default: loginStatus = "Unknown"
        }
    }
}
