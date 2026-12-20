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

    /// Keep the configured model resident so interactive TTFT stays in the low hundreds of ms.
    public func warmModel(keepAlive: String = "24h") async {
        guard let ollama = provider as? OllamaProvider else {
            return
        }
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

    // MARK: - Generation (minimal path for compile recovery)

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

        generationCount &+= 1
        let currentGeneration = generationCount
        let cancellationID = CancellationID()
        activeCancellationID = cancellationID
        activeAssistantMessageID = assistantMessage.id
        pendingContent = ""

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

        if modelAvailability == .missing {
            lastError = OllamaProviderError.modelMissing(configuration.model).localizedDescription
            isGenerating = false
            transitionAssistantState(to: .error)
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
        return ObservationRecord(
            summary: notes.joined(separator: " · "),
            entities: entities,
            provenance: .observed,
            confidence: 0.8
        )
    }

    private func consume(
        _ stream: AsyncThrowingStream<ModelResponseChunk, any Error>,
        generation: UInt64,
        cancellationID: CancellationID,
        assistantMessageID: UUID
    ) async {
        do {
            for try await chunk in stream {
                guard isCurrent(generation, cancellationID) else { return }
                if firstTokenAt == nil, !chunk.content.isEmpty {
                    firstTokenAt = .now
                    if let submittedAt {
                        liveTimeToFirstTokenSeconds = Self.seconds(from: firstTokenAt! - submittedAt)
                    }
                    transitionAssistantState(to: .speaking)
                }
                if !chunk.content.isEmpty {
                    pendingContent += chunk.content
                    updateMessage(assistantMessageID, generation: generation) {
                        $0.content = pendingContent
                        $0.status = .streaming
                    }
                }
                if chunk.isFinal {
                    updateMessage(assistantMessageID, generation: generation) {
                        $0.content = pendingContent
                        $0.status = .complete
                        if let submittedAt {
                            $0.responseDurationSeconds = Self.seconds(from: ContinuousClock.now - submittedAt)
                        }
                        $0.timeToFirstTokenSeconds = liveTimeToFirstTokenSeconds
                    }
                    isGenerating = false
                    activeCancellationID = nil
                    activeAssistantMessageID = nil
                    transitionAssistantState(to: .idle)
                    return
                }
            }
        } catch is CancellationError {
            return
        } catch {
            guard isCurrent(generation, cancellationID) else { return }
            lastError = error.localizedDescription
            updateMessage(assistantMessageID, generation: generation) {
                $0.status = .failed
                $0.content = pendingContent.isEmpty ? "" : pendingContent
            }
            isGenerating = false
            transitionAssistantState(to: .error)
        }
    }

    private func cancelActiveGeneration(incrementGeneration: Bool, keepThinking: Bool = false) {
        if incrementGeneration {
            generationCount &+= 1
        }
        generationTask?.cancel()
        generationTask = nil
        activeCancellationID = nil
        activeAssistantMessageID = nil
        pendingContent = ""
        isGenerating = false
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
