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
    @Published public var performanceProfile: PerformanceProfile = .balanced
    @Published public private(set) var liveViewStatus = LiveViewStatus()
    @Published public private(set) var intelligenceTask: IntelligenceTaskState?
    @Published public private(set) var liveViewError: String?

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

    // MARK: - Memory (M3)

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

    // MARK: - Backend / generation (M1–M3)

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

        let history = conversations[conversationIndex].messages
            .filter { $0.id != assistantMessage.id && $0.status == .complete }
            .map { ModelRequestMessage(role: $0.role, content: $0.content) }
        let request = ModelRequest(
            configuration: configuration,
            messages: history,
            options: performanceProfile.options
        )

        if modelAvailability == .missing {
            finishGeneration(
                generation: currentGeneration,
                assistantMessageID: assistantMessage.id,
                error: OllamaProviderError.modelMissing(configuration.model)
            )
            return
        }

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

    // MARK: - Live View (M4)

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

    // MARK: - Intelligence pipeline (M4)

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

        var entities: [WorldEntity] = []
        if let app = screen.detectedAppName, !app.isEmpty {
            entities.append(
                WorldEntity(
                    type: .application,
                    name: app,
                    properties: [
                        WorldProperty(key: "source", value: "live-view", provenance: .observed)
                    ],
                    stateKind: .current,
                    provenance: .observed,
                    confidence: 0.85
                )
            )
        }
        if let title = screen.detectedWindowTitle, !title.isEmpty {
            entities.append(
                WorldEntity(
                    type: .window,
                    name: title,
                    properties: [
                        WorldProperty(key: "contentHash", value: screen.contentHash, provenance: .observed),
                        WorldProperty(key: "size", value: "\(screen.width)x\(screen.height)", provenance: .observed)
                    ],
                    stateKind: .current,
                    provenance: .observed,
                    confidence: 0.8
                )
            )
        }

        let snapshot = WorldSnapshot(
            entities: entities,
            capturedAt: screen.capturedAt,
            label: "live-view-\(screen.id.uuidString.prefix(8))"
        )

        return ObservationRecord(
            stepID: UUID(),
            notes: notes,
            observedEntityIDs: entities.map(\.id),
            snapshot: snapshot,
            createdAt: screen.capturedAt
        )
    }

    // MARK: - Private generation helpers

    private func startTimer() {
        timerTask?.cancel()
        timerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(100))
                } catch {
                    return
                }
                guard let self, let submittedAt = self.submittedAt else { return }
                let elapsed = ContinuousClock.now - submittedAt
                self.liveElapsedSeconds = Self.seconds(from: elapsed)
            }
        }
    }

    private func stopTimer() {
        timerTask?.cancel()
        timerTask = nil
    }

    private static func seconds(from duration: Duration) -> Double {
        let components = duration.components
        return Double(components.seconds) + Double(components.attoseconds) / 1e18
    }

    private func persistActiveConversation() {
        guard let conversation = activeConversation else { return }
        Task { [memoryEngine] in
            try? await memoryEngine.saveConversation(conversation)
            for (index, message) in conversation.messages.enumerated() {
                try? await memoryEngine.saveMessage(
                    message,
                    conversationID: conversation.id,
                    position: index
                )
            }
        }
    }

    private func consume(
        _ stream: AsyncThrowingStream<ModelResponseChunk, any Error>,
        generation: UInt64,
        cancellationID: CancellationID,
        assistantMessageID: UUID
    ) async {
        let flushTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(40))
                } catch {
                    return
                }
                guard let self, self.isCurrent(generation, cancellationID) else { return }
                self.flushPending(generation: generation, cancellationID: cancellationID)
            }
        }
        defer { flushTask.cancel() }

        do {
            for try await chunk in stream {
                guard isCurrent(generation, cancellationID) else { return }
                try Task.checkCancellation()
                if !chunk.content.isEmpty, firstTokenAt == nil {
                    let now = ContinuousClock.now
                    firstTokenAt = now
                    if let submittedAt {
                        liveTimeToFirstTokenSeconds = Self.seconds(from: now - submittedAt)
                    }
                }
                pendingContent += chunk.content

                if chunk.isFinal {
                    flushPending(generation: generation, cancellationID: cancellationID)
                    guard let message = message(withID: assistantMessageID), !message.content.isEmpty else {
                        finishGeneration(
                            generation: generation,
                            assistantMessageID: assistantMessageID,
                            error: EngineError.invalidResponse(engine: configuration.model, reason: "The model returned an empty response.")
                        )
                        return
                    }
                    updateMessage(assistantMessageID, generation: generation) {
                        $0.status = .complete
                    }
                    if let submittedAt {
                        let elapsed = ContinuousClock.now - submittedAt
                        let duration = Self.seconds(from: elapsed)
                        updateMessage(assistantMessageID, generation: generation) {
                            $0.responseDurationSeconds = max(0, duration)
                            $0.timeToFirstTokenSeconds = liveTimeToFirstTokenSeconds
                            $0.tokensPerSecond = chunk.metrics?.tokensPerSecond
                            $0.modelLoadDurationSeconds = chunk.metrics?.loadDurationSeconds
                            $0.isColdStart = nil
                        }
                        liveElapsedSeconds = max(0, duration)
                    }
                    persistActiveConversation()
                    logger.info(
                        "Generation \(generation) completed: duration=\(String(format: "%.3f", liveElapsedSeconds))s ttft=\(liveTimeToFirstTokenSeconds.map { String(format: "%.3f", $0) } ?? "unavailable") throughput=\(chunk.metrics?.tokensPerSecond.map { String(format: "%.1f", $0) } ?? "unavailable")"
                    )
                    stopTimer()
                    finishGeneration(generation: generation)
                    return
                }
            }
            guard isCurrent(generation, cancellationID) else { return }
            flushPending(generation: generation, cancellationID: cancellationID)
            finishGeneration(
                generation: generation,
                assistantMessageID: assistantMessageID,
                error: OllamaProviderError.invalidResponse
            )
        } catch is CancellationError {
            guard isCurrent(generation, cancellationID) else { return }
            markCancelled(assistantMessageID, generation: generation)
            finishGeneration(generation: generation)
        } catch {
            guard isCurrent(generation, cancellationID) else { return }
            flushPending(generation: generation, cancellationID: cancellationID)
            finishGeneration(
                generation: generation,
                assistantMessageID: assistantMessageID,
                error: error
            )
        }
    }

    private func flushPending(generation: UInt64, cancellationID: CancellationID) {
        guard isCurrent(generation, cancellationID), !pendingContent.isEmpty else { return }
        let chunk = pendingContent
        pendingContent = ""
        guard let assistantMessageID = activeAssistantMessageID else { return }
        updateMessage(assistantMessageID, generation: generation) {
            $0.content += chunk
        }
        if assistantState == .thinking {
            transitionAssistantState(to: .speaking)
        }
    }

    private func finishGeneration(
        generation: UInt64,
        assistantMessageID: UUID? = nil,
        error: (any Error)? = nil
    ) {
        guard generationCount == generation else { return }
        isGenerating = false
        generationTask = nil
        activeCancellationID = nil
        activeAssistantMessageID = nil
        pendingContent = ""
        stopTimer()
        submittedAt = nil
        firstTokenAt = nil

        if let error {
            lastError = error.localizedDescription
            if error is URLError {
                backendStatus = .disconnected
                providerAvailability = ProviderAvailability(backendStatus: .disconnected)
            }
            if let assistantMessageID {
                updateMessage(assistantMessageID, generation: generation) {
                    $0.status = .failed
                }
            }
            transitionAssistantState(to: .error)
            persistActiveConversation()
        } else if assistantState == .thinking || assistantState == .speaking {
            transitionAssistantState(to: .idle)
        }
    }

    private func markCancelled(_ messageID: UUID, generation: UInt64) {
        updateMessage(messageID, generation: generation) {
            $0.status = .cancelled
            $0.responseDurationSeconds = liveElapsedSeconds
            $0.timeToFirstTokenSeconds = liveTimeToFirstTokenSeconds
        }
        persistActiveConversation()
        logger.warning(
            "Generation \(generation) cancelled: duration=\(String(format: "%.3f", liveElapsedSeconds))s ttft=\(liveTimeToFirstTokenSeconds.map { String(format: "%.3f", $0) } ?? "unavailable")"
        )
        stopTimer()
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
            persistActiveConversation()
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

    private func message(withID id: UUID) -> ConversationMessage? {
        activeConversation?.messages.first { $0.id == id }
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
}
