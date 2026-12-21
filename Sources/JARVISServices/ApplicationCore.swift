import Combine
import Foundation
import JARVISCore

@MainActor
public final class ApplicationCore: ObservableObject {
    @Published public private(set) var conversations: [Conversation]
    @Published public private(set) var activeConversationID: UUID
    @Published public private(set) var assistantState: AssistantState = .idle
    @Published public private(set) var backendStatus: BackendStatus = .notConfigured
    @Published public private(set) var providerAvailability = ProviderAvailability(backendStatus: .notConfigured)
    @Published public private(set) var modelAvailability: ModelAvailability = .unknown
    @Published public private(set) var isGenerating = false
    @Published public private(set) var lastError: String?
    @Published public private(set) var memories: [MemoryItem] = []
    @Published public private(set) var memorySearchResults: [MemorySearchResult] = []
    @Published public private(set) var liveElapsedSeconds: Double = 0
    @Published public private(set) var liveTimeToFirstTokenSeconds: Double?
    @Published public private(set) var memoryError: String?
    @Published public var configuration: ModelConfiguration
    @Published public var performanceProfile: PerformanceProfile = .turbo
    @Published public private(set) var liveViewStatus = LiveViewStatus()
    @Published public private(set) var intelligenceTask: IntelligenceTaskState?
    @Published public private(set) var liveViewError: String?
    @Published public private(set) var autonomyProgress: AutonomyTaskProgress?
    @Published public var computerControlEnabledPreference: Bool = UserDefaults.standard.object(forKey: "jarvis.computerControlEnabled") == nil ? true : UserDefaults.standard.bool(forKey: "jarvis.computerControlEnabled")

    private let provider: any ModelProvider
    private let memoryEngine: any MemoryEngine
    private let worldModel: InMemoryWorldModel
    private let liveViewService: LiveViewService
    private let intelligencePipeline: IntelligencePipeline
    private let modelManager: ModelManager
    private var generationCount: UInt64 = 0
    private var availabilityGeneration: UInt64 = 0
    private var activeCancellationID: CancellationID?
    private var activeAssistantMessageID: UUID?
    private var generationTask: Task<Void, Never>?
    private var pendingContent = ""
    private let logger = JARVISLogger(category: .generation)
    private var submittedAt: ContinuousClock.Instant?
    private var firstTokenAt: ContinuousClock.Instant?
    private var timerTask: Task<Void, Never>?
    private var coldStartGenerationIDs: Set<UUID> = []

    public init(
        provider: any ModelProvider = OllamaProvider(),
        configuration: ModelConfiguration = ModelConfiguration(),
        memoryEngine: any MemoryEngine = SQLiteMemoryStore(),
        capturer: (any ScreenCapturing)? = nil,
        worldModel: InMemoryWorldModel? = nil
    ) {
        let initialConversation = Conversation()
        conversations = [initialConversation]
        activeConversationID = initialConversation.id
        self.provider = provider
        self.configuration = configuration
        self.memoryEngine = memoryEngine

        let sharedWorld = worldModel ?? InMemoryWorldModel()
        self.worldModel = sharedWorld
        let resolvedCapturer: any ScreenCapturing
        if let capturer {
            resolvedCapturer = capturer
        } else {
            #if canImport(ScreenCaptureKit)
            if #available(macOS 14.0, *) {
                resolvedCapturer = ScreenCaptureKitService()
            } else {
                resolvedCapturer = MockScreenCaptureService()
            }
            #else
            resolvedCapturer = MockScreenCaptureService()
            #endif
        }
        self.liveViewService = LiveViewService(capturer: resolvedCapturer, worldModel: sharedWorld)
        self.intelligencePipeline = IntelligencePipeline(worldModel: sharedWorld)
        self.modelManager = ModelManager(provider: provider, host: configuration.host)
    }

    public var activeConversation: Conversation? {
        conversations.first { $0.id == activeConversationID }
    }

    public func initializeMemory() async {
        do {
            try await memoryEngine.initialize()
            _ = try await memoryEngine.applyRetention(now: .now)
            let restored = try await memoryEngine.loadConversations()
            if !restored.isEmpty {
                conversations = restored
                activeConversationID = restored[0].id
            }
            memories = try await memoryEngine.loadMemories(tier: nil)
            memoryError = nil
        } catch {
            memoryError = error.localizedDescription
        }
    }

    public func createMemory(title: String, content: String, tier: MemoryTier = .longTerm) async {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let content = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !content.isEmpty else { return }
        let memory = MemoryItem(title: title, content: content, tier: tier)
        do {
            try await memoryEngine.saveMemory(memory)
            memories = try await memoryEngine.loadMemories(tier: nil)
            memoryError = nil
        } catch {
            memoryError = error.localizedDescription
        }
    }

    public func updateMemory(_ memory: MemoryItem) async {
        do {
            var updated = memory
            updated.updatedAt = .now
            try await memoryEngine.saveMemory(updated)
            memories = try await memoryEngine.loadMemories(tier: nil)
            memoryError = nil
        } catch {
            memoryError = error.localizedDescription
        }
    }

    public func deleteMemory(id: UUID) async {
        do {
            try await memoryEngine.deleteMemory(id: id)
            memories = try await memoryEngine.loadMemories(tier: nil)
            memorySearchResults.removeAll { $0.id == id }
            memoryError = nil
        } catch {
            memoryError = error.localizedDescription
        }
    }

    public func searchMemory(_ query: String) async {
        do {
            memorySearchResults = try await memoryEngine.search(query: query, limit: 50)
            memoryError = nil
        } catch {
            memorySearchResults = []
            memoryError = error.localizedDescription
        }
    }

    public func setConversationSaved(_ conversationID: UUID, isSaved: Bool) async {
        do {
            try await memoryEngine.setConversationSaved(id: conversationID, isSaved: isSaved)
            if let index = conversationIndex(conversationID) {
                conversations[index].isSaved = isSaved
            }
        } catch {
            memoryError = error.localizedDescription
        }
    }

    public func renameConversation(_ conversationID: UUID, title: String) async {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let index = conversationIndex(conversationID) else { return }
        conversations[index].title = title
        conversations[index].updatedAt = .now
        do {
            try await memoryEngine.saveConversation(conversations[index])
        } catch {
            memoryError = error.localizedDescription
        }
    }

    public func deleteConversation(_ conversationID: UUID) async {
        do {
            try await memoryEngine.deleteConversation(id: conversationID)
            conversations.removeAll { $0.id == conversationID }
            if activeConversationID == conversationID {
                if conversations.isEmpty {
                    createConversation()
                } else if let first = conversations.first {
                    activeConversationID = first.id
                }
            }
        } catch {
            memoryError = error.localizedDescription
        }
    }

    public func importLegacyDatabase(at url: URL) async -> LegacyImportResult? {
        do {
            let result = try await memoryEngine.importLegacyDatabase(at: url)
            conversations = try await memoryEngine.loadConversations()
            if let first = conversations.first {
                activeConversationID = first.id
            }
            memoryError = nil
            return result
        } catch {
            memoryError = error.localizedDescription
            return nil
        }
    }

    public func loadWorkingContext() async -> [String: String] {
        do {
            let context = try await memoryEngine.loadWorkingContext()
            memoryError = nil
            return context
        } catch {
            memoryError = error.localizedDescription
            return [:]
        }
    }

    public func setWorkingContext(key: String, value: String) async {
        do {
            try await memoryEngine.setWorkingContext(key: key, value: value)
            memoryError = nil
        } catch {
            memoryError = error.localizedDescription
        }
    }

    public func clearWorkingContext(key: String? = nil) async {
        do {
            try await memoryEngine.clearWorkingContext(key: key)
            memoryError = nil
        } catch {
            memoryError = error.localizedDescription
        }
    }

    public func warmModel(keepAlive: String = "24h") async {
        guard let ollama = provider as? OllamaProvider else { return }
        await ollama.warm(configuration: configuration, keepAlive: keepAlive)
        await refreshAvailability()
    }

    public func refreshAvailability() async {
        availabilityGeneration &+= 1
        let currentCheck = availabilityGeneration
        backendStatus = .connecting
        modelAvailability = .unknown
        let checkedConfiguration = configuration
        let result = await provider.checkAvailability(configuration: checkedConfiguration)
        guard availabilityGeneration == currentCheck, configuration == checkedConfiguration else { return }
        guard !Task.isCancelled else {
            providerAvailability = ProviderAvailability(backendStatus: .notConfigured)
            backendStatus = .notConfigured
            return
        }
        providerAvailability = result
        backendStatus = result.backendStatus
        modelAvailability = result.availability(of: configuration.model)
    }

    public func configure(host: String, model: String) async {
        let updated = ModelConfiguration(host: host, model: model.trimmingCharacters(in: .whitespacesAndNewlines))
        do {
            _ = try updated.validatedBaseURL()
            cancelActiveGeneration(incrementGeneration: true)
            if assistantState == .thinking {
                transitionAssistantState(to: .idle)
            }
            configuration = updated
            providerAvailability = ProviderAvailability(backendStatus: .notConfigured)
            backendStatus = .notConfigured
            modelAvailability = .unknown
            lastError = nil
            await refreshAvailability()
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func createConversation() {
        cancelActiveGeneration(incrementGeneration: true)
        let conversation = Conversation()
        conversations.insert(conversation, at: 0)
        activeConversationID = conversation.id
        lastError = nil
        Task { [memoryEngine] in
            try? await memoryEngine.saveConversation(conversation)
        }
        if assistantState == .error {
            transitionAssistantState(to: .idle)
        }
    }

    public func selectConversation(_ id: UUID) {
        guard conversations.contains(where: { $0.id == id }) else { return }
        cancelActiveGeneration(incrementGeneration: true)
        activeConversationID = id
        lastError = nil
        if assistantState == .error {
            transitionAssistantState(to: .idle)
        }
    }

    public func sendMessage(_ rawText: String) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let conversationIndex = conversationIndex(activeConversationID) else { return }

        cancelActiveGeneration(incrementGeneration: true, keepThinking: true)
        let userMessage = ConversationMessage(role: .user, content: text)
        let assistantMessage = ConversationMessage(
            role: .assistant,
            content: "",
            status: .streaming
        )
        conversations[conversationIndex].messages.append(userMessage)
        conversations[conversationIndex].messages.append(assistantMessage)
        conversations[conversationIndex].updatedAt = .now
        if conversations[conversationIndex].messages.filter({ $0.role == .user }).count == 1 {
            conversations[conversationIndex].title = String(text.prefix(48))
        }

        lastError = nil
        if assistantState == .error {
            transitionAssistantState(to: .idle)
        }
        transitionAssistantState(to: .thinking)
        isGenerating = true
        liveElapsedSeconds = 0
        liveTimeToFirstTokenSeconds = nil
        submittedAt = .now
        firstTokenAt = nil
        startTimer()

        generationCount &+= 1
        let currentGeneration = generationCount
        let cancellationID = CancellationID()
        activeCancellationID = cancellationID
        activeAssistantMessageID = assistantMessage.id
        pendingContent = ""
        Task { [memoryEngine] in
            try? await memoryEngine.saveConversation(conversations[conversationIndex])
            try? await memoryEngine.saveMessage(
                userMessage,
                conversationID: conversations[conversationIndex].id,
                position: conversations[conversationIndex].messages.count - 2
            )
            try? await memoryEngine.saveMessage(
                assistantMessage,
                conversationID: conversations[conversationIndex].id,
                position: conversations[conversationIndex].messages.count - 1
            )
        }

        // Unified capability routing — same chat, same assistant.
        let classified = IntentClassifier.classify(text)
        let lower = text.lowercased()

        if lower == "approve" || lower == "yes" || lower == "confirm" {
            generationTask = Task { [weak self] in
                await self?.handleAutonomyApproval(
                    generation: currentGeneration,
                    cancellationID: cancellationID,
                    assistantMessageID: assistantMessage.id
                )
            }
            return
        }

        if classified.intent == .computerControl || classified.intent == .screenObservation {
            generationTask = Task { [weak self] in
                await self?.runComputerCapability(
                    text: text,
                    intent: classified,
                    generation: currentGeneration,
                    cancellationID: cancellationID,
                    assistantMessageID: assistantMessage.id
                )
            }
            return
        }

        if modelAvailability == .missing {
            finishGeneration(
                generation: currentGeneration,
                assistantMessageID: assistantMessage.id,
                error: OllamaProviderError.modelMissing(configuration.model)
            )
            return
        }

        let history = conversations[conversationIndex].messages
            .filter { $0.id != assistantMessage.id && $0.status == .complete }
            .map { ModelRequestMessage(role: $0.role, content: $0.content) }
        let request = ModelRequest(
            configuration: configuration,
            messages: history,
            options: performanceProfile.options,
            keepAlive: "24h",
            think: false
        )

        let provider = self.provider
        generationTask = Task { [weak self] in
            let stream = await provider.streamChat(request)
            await self?.consume(
                stream,
                generation: currentGeneration,
                cancellationID: cancellationID,
                assistantMessageID: assistantMessage.id
            )
        }
    }

    public func stopGeneration() {
        guard isGenerating else { return }
        cancelActiveGeneration(incrementGeneration: true)
        if assistantState == .thinking || assistantState == .speaking {
            transitionAssistantState(to: .idle)
        }
    }

    // MARK: - Unified computer capability (chat-native)

    private func runComputerCapability(
        text: String,
        intent: ClassifiedIntent,
        generation: UInt64,
        cancellationID: CancellationID,
        assistantMessageID: UUID
    ) async {
        guard isCurrent(generation, cancellationID) else { return }
        updateMessage(assistantMessageID, generation: generation) {
            $0.content = AutonomyChatPresenter.progressLine(.understanding, detail: intent.reason)
        }

        let allowExecution = computerControlEnabledPreference && (intent.isLowRisk || intent.intent == .screenObservation)
        let orch = sharedAutonomyOrchestrator()

        updateMessage(assistantMessageID, generation: generation) {
            $0.content = AutonomyChatPresenter.progressLine(.planning, detail: "")
        }

        let progress = await orch.start(
            goal: text,
            allowExecution: allowExecution,
            classified: intent
        )
        guard isCurrent(generation, cancellationID) else { return }
        autonomyProgress = progress

        var reply = AutonomyChatPresenter.finalMessage(for: progress, intent: intent)
        if !computerControlEnabledPreference && intent.intent == .computerControl {
            reply = "Computer control is disabled in Settings, so I only planned this.\n\n" + reply
        }

        finishComputerReply(
            generation: generation,
            cancellationID: cancellationID,
            assistantMessageID: assistantMessageID,
            content: reply,
            failed: progress.phase == .failed
        )
    }

    private func handleAutonomyApproval(
        generation: UInt64,
        cancellationID: CancellationID,
        assistantMessageID: UUID
    ) async {
        guard isCurrent(generation, cancellationID) else { return }
        guard let id = autonomyProgress?.id else {
            finishComputerReply(
                generation: generation,
                cancellationID: cancellationID,
                assistantMessageID: assistantMessageID,
                content: "There is no pending computer-control task to approve.",
                failed: false
            )
            return
        }
        let orch = sharedAutonomyOrchestrator()
        await orch.approve(taskID: id)
        let progress = await orch.progress(id: id)
        autonomyProgress = progress
        let intent = IntentClassifier.classify(progress?.goal ?? "")
        let reply = AutonomyChatPresenter.finalMessage(
            for: progress ?? AutonomyTaskProgress(goal: "", phase: .failed, statusMessage: "Missing task"),
            intent: intent
        )
        finishComputerReply(
            generation: generation,
            cancellationID: cancellationID,
            assistantMessageID: assistantMessageID,
            content: reply,
            failed: progress?.phase == .failed
        )
    }

    private func finishComputerReply(
        generation: UInt64,
        cancellationID: CancellationID,
        assistantMessageID: UUID,
        content: String,
        failed: Bool
    ) {
        guard isCurrent(generation, cancellationID) else { return }
        updateMessage(assistantMessageID, generation: generation) {
            $0.content = content
            $0.status = failed ? .failed : .complete
            $0.responseDurationSeconds = liveElapsedSeconds
        }
        isGenerating = false
        stopTimer()
        activeCancellationID = nil
        activeAssistantMessageID = nil
        generationTask = nil
        transitionAssistantState(to: failed ? .error : .idle)
        if let conversationIndex = conversationIndex(activeConversationID) {
            let conversation = conversations[conversationIndex]
            Task { [memoryEngine] in
                try? await memoryEngine.saveConversation(conversation)
            }
        }
    }

    public func emergencyStopComputerControl() async {
        let orch = sharedAutonomyOrchestrator()
        await orch.requestEmergencyStop()
        if let id = autonomyProgress?.id {
            autonomyProgress = await orch.progress(id: id)
        }
        stopGeneration()
    }

    public func setComputerControlEnabled(_ enabled: Bool) {
        computerControlEnabledPreference = enabled
        UserDefaults.standard.set(enabled, forKey: "jarvis.computerControlEnabled")
    }

    // MARK: - Live View

    public func refreshLiveViewStatus() async {
        liveViewStatus = await liveViewService.currentStatus()
        liveViewError = liveViewStatus.lastError
    }

    public func startLiveView(target: LiveViewTarget) async {
        liveViewError = nil
        do {
            await modelManager.refresh()
            let vision = await modelManager.currentStatus().activeVisionModel
            await liveViewService.setVisionModel(vision)
            try await liveViewService.start(target: target)
            await refreshLiveViewStatus()
        } catch {
            liveViewError = error.localizedDescription
            await refreshLiveViewStatus()
        }
    }

    public func pauseLiveView() async {
        await liveViewService.pause()
        await refreshLiveViewStatus()
    }

    public func resumeLiveView() async {
        await liveViewService.resume()
        await refreshLiveViewStatus()
    }

    public func stopLiveView() async {
        await liveViewService.stop()
        await refreshLiveViewStatus()
    }

    public func captureLiveViewOnce() async {
        await liveViewService.captureOnce()
        await refreshLiveViewStatus()
    }

    public func listLiveViewTargets() async -> [LiveViewTarget] {
        do {
            return try await liveViewService.listTargets()
        } catch {
            liveViewError = error.localizedDescription
            return []
        }
    }

    public func runIntelligenceGoal(
        _ statement: String,
        useLiveObservation: Bool = false
    ) async {
        liveViewError = nil
        do {
            var observation: ObservationRecord?
            if useLiveObservation {
                await refreshLiveViewStatus()
                if let screen = liveViewStatus.lastObservation {
                    observation = Self.makeObservationRecord(from: screen)
                }
            }
            let state = try await intelligencePipeline.run(
                goalStatement: statement,
                simulatedObservation: observation
            )
            intelligenceTask = state
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func cancelIntelligenceTask() async {
        guard let id = intelligenceTask?.id else { return }
        await intelligencePipeline.cancel(taskID: id)
        intelligenceTask = await intelligencePipeline.taskState(id: id)
    }

    public func worldModelSnapshot() async -> WorldSnapshot {
        await worldModel.snapshot()
    }

    private static func makeObservationRecord(from screen: ScreenObservation) -> ObservationRecord {
        var notes: [String] = []
        if let summary = screen.summary { notes.append(summary) }
        if let app = screen.detectedAppName { notes.append("Application: \(app)") }
        if let title = screen.detectedWindowTitle { notes.append("Window: \(title)") }
        notes.append("contentHash=\(screen.contentHash)")
        return ObservationRecord(stepID: UUID(), notes: notes)
    }

    // MARK: - Streaming helpers (subset required for compile)

    private func consume(
        _ stream: AsyncThrowingStream<ModelStreamEvent, Error>,
        generation: UInt64,
        cancellationID: CancellationID,
        assistantMessageID: UUID
    ) async {
        do {
            for try await event in stream {
                guard isCurrent(generation, cancellationID) else { return }
                switch event {
                case .token(let token):
                    if firstTokenAt == nil {
                        firstTokenAt = .now
                        if let submittedAt {
                            liveTimeToFirstTokenSeconds = Self.seconds(from: ContinuousClock.now - submittedAt)
                        }
                    }
                    pendingContent += token
                    updateMessage(assistantMessageID, generation: generation) {
                        $0.content = pendingContent
                        $0.status = .streaming
                    }
                case .finished:
                    finishGeneration(generation: generation, assistantMessageID: assistantMessageID, error: nil)
                case .error(let message):
                    finishGeneration(
                        generation: generation,
                        assistantMessageID: assistantMessageID,
                        error: NSError(domain: "JARVIS", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
                    )
                default:
                    break
                }
            }
            if isCurrent(generation, cancellationID) {
                finishGeneration(generation: generation, assistantMessageID: assistantMessageID, error: nil)
            }
        } catch {
            if isCurrent(generation, cancellationID) {
                finishGeneration(generation: generation, assistantMessageID: assistantMessageID, error: error)
            }
        }
    }

    private func finishGeneration(generation: UInt64, assistantMessageID: UUID, error: Error?) {
        guard generationCount == generation else { return }
        if let error {
            updateMessage(assistantMessageID, generation: generation) {
                if $0.content.isEmpty {
                    $0.content = error.localizedDescription
                }
                $0.status = .failed
                $0.responseDurationSeconds = liveElapsedSeconds
            }
            lastError = error.localizedDescription
            transitionAssistantState(to: .error)
        } else {
            updateMessage(assistantMessageID, generation: generation) {
                $0.content = pendingContent.isEmpty ? $0.content : pendingContent
                $0.status = .complete
                $0.responseDurationSeconds = liveElapsedSeconds
                $0.timeToFirstTokenSeconds = liveTimeToFirstTokenSeconds
            }
            transitionAssistantState(to: .idle)
        }
        isGenerating = false
        stopTimer()
        activeCancellationID = nil
        activeAssistantMessageID = nil
        generationTask = nil
        pendingContent = ""
    }

    private func flushPending(generation: UInt64, cancellationID: CancellationID) {
        guard let activeAssistantMessageID, isCurrent(generation, cancellationID) else { return }
        if !pendingContent.isEmpty {
            updateMessage(activeAssistantMessageID, generation: generation) {
                $0.content = pendingContent
            }
        }
    }

    private func startTimer() {
        stopTimer()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 100_000_000)
                await MainActor.run {
                    guard let self, let submittedAt = self.submittedAt else { return }
                    self.liveElapsedSeconds = Self.seconds(from: ContinuousClock.now - submittedAt)
                }
            }
        }
    }

    private func stopTimer() {
        timerTask?.cancel()
        timerTask = nil
    }

    private func cancelActiveGeneration(incrementGeneration: Bool, keepThinking: Bool = false) {
        if let cancellationID = activeCancellationID {
            flushPending(generation: generationCount, cancellationID: cancellationID)
            if let submittedAt {
                liveElapsedSeconds = Self.seconds(from: ContinuousClock.now - submittedAt)
            }
            if let activeAssistantMessageID {
                updateMessage(activeAssistantMessageID, generation: generationCount) {
                    $0.status = .cancelled
                    $0.responseDurationSeconds = liveElapsedSeconds
                    $0.timeToFirstTokenSeconds = liveTimeToFirstTokenSeconds
                }
            }
        }
        if incrementGeneration {
            generationCount &+= 1
        }
        generationTask?.cancel()
        generationTask = nil
        activeCancellationID = nil
        activeAssistantMessageID = nil
        pendingContent = ""
        isGenerating = false
        stopTimer()
        submittedAt = nil
        firstTokenAt = nil
        if !keepThinking, assistantState == .thinking {
            transitionAssistantState(to: .idle)
        }
    }

    private func transitionAssistantState(to nextState: AssistantState) {
        guard assistantState.canTransition(to: nextState) else { return }
        assistantState = nextState
    }

    private func isCurrent(_ generation: UInt64, _ cancellationID: CancellationID) -> Bool {
        generationCount == generation && activeCancellationID == cancellationID
    }

    private func conversationIndex(_ id: UUID) -> Int? {
        conversations.firstIndex { $0.id == id }
    }

    private func updateMessage(
        _ id: UUID,
        generation: UInt64?,
        update: (inout ConversationMessage) -> Void
    ) {
        if let generation, generationCount != generation { return }
        guard let conversationIndex = conversationIndex(activeConversationID),
              let messageIndex = conversations[conversationIndex].messages.firstIndex(where: { $0.id == id }) else {
            return
        }
        update(&conversations[conversationIndex].messages[messageIndex])
        conversations[conversationIndex].updatedAt = .now
    }

    private static func seconds(from duration: ContinuousClock.Duration) -> Double {
        let comps = duration.components
        return Double(comps.seconds) + Double(comps.attoseconds) / 1e18
    }
}
