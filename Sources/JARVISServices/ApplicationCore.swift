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
    @Published public private(set) var localConfiguration: ModelConfiguration
    @Published public private(set) var localModels: [String] = []
    @Published public private(set) var localDiscoveryStatus: String?
    @Published public private(set) var isDiscoveringLocalModels = false
    @Published public private(set) var configuration: ModelConfiguration
    @Published public var performanceProfile: PerformanceProfile = .turbo
    @Published public private(set) var liveViewStatus = LiveViewStatus()
    @Published public private(set) var intelligenceTask: IntelligenceTaskState?
    @Published public private(set) var liveViewError: String?
    @Published public private(set) var autonomyProgress: AutonomyTaskProgress?
    @Published public private(set) var autonomyMessageID: UUID?
    @Published public private(set) var autonomyConversationID: UUID?
    @Published public private(set) var computerControlEnabledPreference = UserDefaults.standard.bool(forKey: "jarvis.computerControlEnabled")
    @Published public private(set) var emergencyStopped = false
    @Published public private(set) var activity: [ActivityItem] = []
    // Trusted app-owned commands are routed before desktop automation.
    public var nativeCommandHandler: (@MainActor (String) -> Bool)?
    private let orchestrator: AutonomyOrchestrator

    private func record(_ title: String, detail: String? = nil) {
        activity.insert(ActivityItem(title: title, detail: detail, occurredAt: .now), at: 0)
        activity = Array(activity.prefix(100))
    }

    public func sharedAutonomyOrchestrator() -> AutonomyOrchestrator { orchestrator }

    private let provider: any ModelProvider
    private let memoryEngine: any MemoryEngine
    private let worldModel: InMemoryWorldModel
    private let liveViewService: LiveViewService
    private let intelligencePipeline: IntelligencePipeline
    @Published public var fastModel = ""
    @Published public private(set) var approvedNotes: Set<UUID> = []
    @Published public private(set) var recalledTitles: [String] = []
    @Published public private(set) var lastRoutedModel: String?

    public func setRecall(_ id: UUID, enabled: Bool) {
        if enabled, memories.contains(where: { $0.id == id && $0.tier == .longTerm }) {
            approvedNotes.insert(id)
        } else {
            approvedNotes.remove(id)
            recalledTitles = []
        }
    }

    /// Which model does a piece of work. The light Gemini is quick, the strong one takes over when it matters.
    private func worker(hard: Bool) -> (configuration: ModelConfiguration, provider: any ModelProvider) {
        configuration.usesGemini ? (GeminiStrength.load().configuration(hard: hard), GeminiProvider()) : (configuration, provider)
    }

    /// Reads one whole answer, with a time limit.
    private func complete(_ request: ModelRequest, by active: any ModelProvider, seconds: Int, limit: Int = 64_000, early: (@Sendable (String) -> Bool)? = nil) async throws -> String {
        try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask {
                var text = ""
                for try await chunk in await active.streamChat(request) {
                    try Task.checkCancellation()
                    text += chunk.content
                    if chunk.isFinal || text.utf8.count > limit || early?(text) == true { break }
                }
                return text
            }
            group.addTask {
                try await Task.sleep(for: .seconds(seconds))
                throw EngineError.operationFailed(engine: "AI model", reason: "It took too long to answer.")
            }
            defer { group.cancelAll() }
            guard let text = try await group.next() else { throw EngineError.unavailable(engine: "AI model") }
            return text
        }
    }

    /// One round of the agent loop. Stops reading early when the model answers "chat".
    /// Long work, corrected answers and anything marked hard go to the stronger Gemini.
    public func agentDecision(_ messages: [AgentMessage], audio: Data? = nil, system: String? = nil, hard: Bool = false) async throws -> String {
        guard configuration.isLocalEndpoint || configuration.usesGemini else { throw EngineError.unavailable(engine: "Local Ollama") }
        let corrected = messages.last?.content.hasPrefix(AgentPrompt.correction) == true
        let (route, active) = worker(hard: hard || corrected || messages.count >= 5)
        let request = ModelRequest(configuration: route,
            messages: messages.map { .init(role: $0.fromUser ? .user : .assistant, content: $0.content) },
            options: .init(temperature: 0.2, numPredict: 5000, numContext: 12_288), keepAlive: "30m", think: false, outputFormat: .json,
            audioWAV: route.usesGemini ? audio : nil, system: system, schema: AgentSchema.decision, effort: .low)
        return try await complete(request, by: active, seconds: 75) { $0.count < 80 && AgentDecision.isEarlyChat($0) }
    }

    /// JARVIS's illustrator, using the model the user chose.
    public func artist() -> DrawingArtist {
        let (route, active) = worker(hard: true)
        return DrawingArtist(canLook: route.usesGemini) { [weak self] system, text, schema, image, effort in
            guard let self else { throw CancellationError() }
            let request = ModelRequest(configuration: route, messages: [.init(role: .user, content: text)],
                options: .init(temperature: 0.5, numPredict: route.usesGemini ? 16_000 : 6000, numContext: 16_384), keepAlive: "30m", think: false, outputFormat: .json,
                system: system, schema: schema, imagePNG: image, effort: effort)
            return try await self.complete(request, by: active, seconds: route.usesGemini ? 100 : 170, limit: 200_000)
        }
    }

    /// Opens a finished picture in a browser, where it draws itself.
    public func show(_ picture: Picture, browser: String?) async -> AgentOutcome {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("JARVIS-Drawings", isDirectory: true)
        let file = folder.appendingPathComponent(UUID().uuidString + ".html")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(picture.page.utf8).write(to: file, options: .atomic)
        } catch { return .init(error.localizedDescription, succeeded: false) }
        return await BrowserWindow.open(file, in: browser)
    }

    public func interpretTurn(_ text: String, focus: ConversationFocus) async -> NaturalTurn {
        let active: any ModelProvider = configuration.usesGemini ? GeminiProvider() : provider
        return await NaturalTurnPlanner.plan(text, focus: focus, configuration: configuration, provider: active)
    }

    public func proposeAction(_ goal: String) async throws -> String {
        guard !configuration.usesGemini, let ollama = provider as? OllamaProvider else {
            throw ComputerControlError.unsupported("Local Ollama required")
        }
        guard modelAvailability == .installed else { throw EngineError.unavailable(engine: "Local model") }
        return try await ollama.propose(goal: goal, configuration: configuration)
    }
    private var generationCount: UInt64 = 0
    private var availabilityGeneration: UInt64 = 0
    private var activeCancellationID: CancellationID?
    private var activeAssistantMessageID: UUID?
    private var generationTask: Task<Void, Never>?
    private var pendingContent = ""
    private var submittedAt: ContinuousClock.Instant?
    private var firstTokenAt: ContinuousClock.Instant?
    private var timerTask: Task<Void, Never>?
    private var writeTail: Task<Void, Never>?
    private var memoryStarted = false
    private var searchRevision = 0
    private var deleting: Set<UUID> = []

    // Queue immutable snapshots in submission order. Never carry an array index across an await.
    private func persist(_ conversation: Conversation) {
        guard memoryStarted, !deleting.contains(conversation.id) else { return }
        writeTail = Task { [weak self, memoryEngine, previous = writeTail] in
            await previous?.value
            do { try await memoryEngine.saveTurn(conversation) }
            catch { self?.memoryError = error.localizedDescription }
        }
    }

    public func flushMemoryWrites() async { await writeTail?.value }

    public init(
        provider: any ModelProvider = OllamaProvider(),
        configuration: ModelConfiguration = ModelConfiguration(),
        savedLocalConfiguration: ModelConfiguration? = nil,
        memoryEngine: any MemoryEngine = SQLiteMemoryStore(),
        capturer: (any ScreenCapturing)? = nil,
        worldModel: InMemoryWorldModel? = nil
    ) {
        let initialConversation = Conversation()
        conversations = [initialConversation]
        activeConversationID = initialConversation.id
        self.provider = provider
        self.configuration = configuration
        if configuration.isLocalEndpoint {
            self.localConfiguration = configuration
        } else if let savedLocalConfiguration, savedLocalConfiguration.isLocalEndpoint {
            self.localConfiguration = savedLocalConfiguration
        } else {
            self.localConfiguration = ModelConfiguration()
        }
        self.memoryEngine = memoryEngine
        let sharedWorld = worldModel ?? InMemoryWorldModel()
        self.worldModel = sharedWorld
        self.orchestrator = AutonomyOrchestrator(worldModel: sharedWorld)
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
    }

    public var activeConversation: Conversation? {
        conversations.first { $0.id == activeConversationID }
    }

    public func initializeMemory() async {
        guard !memoryStarted else { return }
        memoryStarted = true
        let original = activeConversationID
        do {
            try await memoryEngine.initialize()
            _ = try await memoryEngine.applyRetention(now: .now)
            let restored = try await memoryEngine.loadConversations()
            if activeConversationID != original || activeConversation?.messages.isEmpty == false {
                let ids = Set(conversations.map(\.id))
                conversations += restored.filter { !ids.contains($0.id) }
            } else if !restored.isEmpty {
                conversations = restored
                activeConversationID = restored[0].id
            }
            record("Local memory opened")
            memories = try await memoryEngine.loadMemories(tier: nil)
            memoryError = nil
        } catch { memoryStarted = false; memoryError = error.localizedDescription }
    }

    @discardableResult
    public func createMemory(title: String, content: String, tier: MemoryTier = .longTerm) async -> UUID? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let content = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !content.isEmpty else { return nil }
        do {
            let note = MemoryItem(title: title, content: content, tier: tier)
            try await memoryEngine.saveMemory(note)
            memories = try await memoryEngine.loadMemories(tier: nil)
            memoryError = nil
            return note.id
        } catch { memoryError = error.localizedDescription; return nil }
    }

    public func updateMemory(_ memory: MemoryItem) async {
        do {
            setRecall(memory.id, enabled: false)
            guard !memory.title.isEmpty, !memory.content.isEmpty else {
                memoryError = "A saved note needs a title and content."
                return
            }
            var updated = memory
            updated.updatedAt = .now
            try await memoryEngine.saveMemory(updated)
            searchRevision += 1
            memorySearchResults.removeAll { $0.id == memory.id }
            memories = try await memoryEngine.loadMemories(tier: nil)
            memoryError = nil
        } catch { memoryError = error.localizedDescription }
    }

    public func deleteMemory(id: UUID) async {
        do {
            setRecall(id, enabled: false)
            searchRevision += 1
            try await memoryEngine.deleteMemory(id: id)
            memories = try await memoryEngine.loadMemories(tier: nil)
            memorySearchResults.removeAll { $0.id == id }
            memoryError = nil
        } catch { memoryError = error.localizedDescription }
    }

    public func searchMemory(_ query: String) async {
        searchRevision += 1
        let revision = searchRevision
        do {
            let results = try await memoryEngine.search(query: query, limit: 50)
            guard revision == searchRevision else { return }
            memorySearchResults = results
            memoryError = nil
        } catch {
            guard revision == searchRevision else { return }
            memorySearchResults = []
            memoryError = error.localizedDescription
        }
    }

    public func setConversationSaved(_ conversationID: UUID, isSaved: Bool) async {
        guard let index = conversationIndex(conversationID) else { return }
        conversations[index].isSaved = isSaved
        conversations[index].updatedAt = .now
        persist(conversations[index])
        await flushMemoryWrites()
    }

    public func renameConversation(_ conversationID: UUID, title: String) async {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let index = conversationIndex(conversationID) else { return }
        conversations[index].title = title
        conversations[index].updatedAt = .now
        persist(conversations[index])
        await flushMemoryWrites()
    }

    public func deleteConversation(_ conversationID: UUID) async {
        guard deleting.insert(conversationID).inserted else { return }
        defer { deleting.remove(conversationID) }
        do {
            if activeConversationID == conversationID { discardPendingApproval(); stopGeneration() }
            await flushMemoryWrites()
            try await memoryEngine.deleteConversation(id: conversationID)
            searchRevision += 1
            memorySearchResults.removeAll { $0.conversationID == conversationID }
            conversations.removeAll { $0.id == conversationID }
            if activeConversationID == conversationID {
                if conversations.isEmpty { createConversation() }
                else if let first = conversations.first { activeConversationID = first.id }
            }
        } catch { memoryError = error.localizedDescription }
    }

    public func importLegacyDatabase(at url: URL) async -> LegacyImportResult? {
        do {
            await flushMemoryWrites()
            let result = try await memoryEngine.importLegacyDatabase(at: url)
            let restored = try await memoryEngine.loadConversations()
            for thread in restored {
                if let index = conversationIndex(thread.id) {
                    if !isGenerating && thread.messages.count > conversations[index].messages.count {
                        conversations[index] = thread
                    }
                } else if !deleting.contains(thread.id) {
                    conversations.append(thread)
                }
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
            memoryError = nil
            return try await memoryEngine.loadWorkingContext()
        } catch {
            memoryError = error.localizedDescription
            return [:]
        }
    }

    public func setWorkingContext(key: String, value: String) async {
        do {
            try await memoryEngine.setWorkingContext(key: key, value: value)
            memoryError = nil
        } catch { memoryError = error.localizedDescription }
    }

    public func clearWorkingContext(key: String? = nil) async {
        do {
            try await memoryEngine.clearWorkingContext(key: key)
            memoryError = nil
        } catch { memoryError = error.localizedDescription }
    }

    public func warmModel(keepAlive: String = "24h") async {
        guard let ollama = provider as? OllamaProvider, configuration.isLocalEndpoint, modelAvailability == .installed else { return }
        await ollama.warm(configuration: configuration, keepAlive: keepAlive)
        await refreshAvailability()
    }

    public func refreshAvailability() async {
        availabilityGeneration &+= 1
        let currentCheck = availabilityGeneration
        backendStatus = .connecting
        modelAvailability = .unknown
        let checkedConfiguration = configuration
        let selected: any ModelProvider = checkedConfiguration.usesGemini ? GeminiProvider() : provider
        let result = await selected.checkAvailability(configuration: checkedConfiguration)
        guard availabilityGeneration == currentCheck, configuration == checkedConfiguration else { return }
        guard !Task.isCancelled else {
            providerAvailability = ProviderAvailability(backendStatus: .notConfigured)
            backendStatus = .notConfigured
            return
        }
        providerAvailability = result
        backendStatus = result.backendStatus
        if checkedConfiguration.isLocalEndpoint {
            localModels = result.installedModels.filter {
                ModelConfiguration(host: checkedConfiguration.host, model: $0).isLocalEndpoint
            }.sorted()
            localDiscoveryStatus = result.errorMessage
        }
        record(checkedConfiguration.usesGemini ? "Gemini" : "Ollama", detail: result.backendStatus.title)
        modelAvailability = result.availability(of: configuration.model)
    }

    public func refreshLocalModels() async {
        guard !isDiscoveringLocalModels else { return }
        isDiscoveringLocalModels = true
        defer { isDiscoveringLocalModels = false }
        let local = localConfiguration
        let result = await provider.checkAvailability(configuration: local)
        guard local.host == localConfiguration.host else { return }
        localModels = result.installedModels.filter {
            ModelConfiguration(host: local.host, model: $0).isLocalEndpoint
        }.sorted()
        localDiscoveryStatus = result.errorMessage ?? (localModels.isEmpty ? "No local models found." : nil)
    }

    public func configure(host: String, model: String) async {
        await configure(ModelConfiguration(host: host, model: model))
    }

    public func configure(_ updated: ModelConfiguration) async {
        do {
            _ = try updated.validatedBaseURL()
            guard updated.isLocalEndpoint || updated.usesGemini else {
                throw EngineError.operationFailed(engine: "Ollama", reason: "Use a loopback address and local model tag.")
            }
            fastModel = ""
            cancelActiveGeneration(incrementGeneration: true)
            if assistantState == .thinking { transitionAssistantState(to: .idle) }
            if updated.isLocalEndpoint {
                if updated.host != localConfiguration.host {
                    localModels = []
                    localDiscoveryStatus = nil
                }
                localConfiguration = updated
            }
            configuration = updated
            providerAvailability = ProviderAvailability(backendStatus: .notConfigured)
            backendStatus = .notConfigured
            modelAvailability = .unknown
            lastError = nil
            await refreshAvailability()
        } catch { lastError = error.localizedDescription }
    }

    public func createConversation() {
        discardPendingApproval()
        cancelActiveGeneration(incrementGeneration: true)
        let conversation = Conversation()
        conversations.insert(conversation, at: 0)
        activeConversationID = conversation.id
        recalledTitles = []
        lastRoutedModel = nil
        lastError = nil
        persist(conversation)
        if assistantState == .error { transitionAssistantState(to: .idle) }
    }

    public func selectConversation(_ id: UUID) {
        guard conversations.contains(where: { $0.id == id }) else { return }
        cancelActiveGeneration(incrementGeneration: true)
        discardPendingApproval()
        activeConversationID = id
        recalledTitles = []
        lastRoutedModel = nil
        lastError = nil
        if assistantState == .error { transitionAssistantState(to: .idle) }
    }

    public func sendMessage(_ rawText: String, computerPreview: Bool? = nil, approvalID: UUID? = nil, voiceTurn: Bool = false, forceChat: Bool = false) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !deleting.contains(activeConversationID), let conversationIndex = conversationIndex(activeConversationID) else { return }

        if ["stop", "cancel", "emergency stop"].contains(text.lowercased()), isGenerating || autonomyProgress?.needsApproval == true || text.lowercased() == "emergency stop" {
            stopGeneration()
            Task { await emergencyStopComputerControl() }
            return
        }
        if !forceChat, computerPreview == nil, approvalID == nil, nativeCommandHandler?(text) == true {
            return
        }
        if let approvalID {
            guard approvalID == autonomyProgress?.id, autonomyProgress?.needsApproval == true,
                  computerControlEnabledPreference, !emergencyStopped else { return }
        } else { discardPendingApproval() }
        cancelActiveGeneration(incrementGeneration: true, keepThinking: true)
        recalledTitles = []
        lastRoutedModel = nil
        let userMessage = ConversationMessage(role: .user, content: text)
        let assistantMessage = ConversationMessage(role: .assistant, content: "", status: .streaming)
        conversations[conversationIndex].messages.append(userMessage)
        conversations[conversationIndex].messages.append(assistantMessage)
        conversations[conversationIndex].updatedAt = .now
        if conversations[conversationIndex].messages.count == 2 {
            conversations[conversationIndex].title = String(text.prefix(48))
        }

        lastError = nil
        if assistantState == .error { transitionAssistantState(to: .idle) }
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
        persist(conversations[conversationIndex])

        let classified = IntentClassifier.classify(text)

        if let approvalID, approvalID == autonomyProgress?.id, autonomyProgress?.needsApproval == true {
            generationTask = Task { [weak self] in
                await self?.handleAutonomyApproval(generation: currentGeneration, cancellationID: cancellationID, assistantMessageID: assistantMessage.id)
            }
            return
        }

        if !forceChat && (computerPreview != nil || classified.intent == .computerControl || classified.intent == .screenObservation) {
            generationTask = Task { [weak self] in
                await self?.runComputerCapability(text: text, preview: computerPreview == true, intent: classified, generation: currentGeneration, cancellationID: cancellationID, assistantMessageID: assistantMessage.id)
            }
            return
        }

        let route = configuration.usesGemini ? configuration : ChatContext.route(query: text, primary: configuration, fast: fastModel,
            installed: providerAvailability.installedModels, profile: performanceProfile)
        guard route.isLocalEndpoint || route.usesGemini else {
            finishGeneration(generation: currentGeneration, assistantMessageID: assistantMessage.id,
                error: EngineError.unavailable(engine: "Local Ollama"))
            return
        }
        if providerAvailability.availability(of: route.model) == .missing || (modelAvailability == .missing && route.model == configuration.model) {
            finishGeneration(generation: currentGeneration, assistantMessageID: assistantMessage.id,
                             error: OllamaProviderError.modelMissing(route.model))
            return
        }
        if !route.usesGemini && provider is OllamaProvider && !providerAvailability.backendStatus.isConnected {
            generationTask = Task { [weak self] in
                guard let self else { return }
                await self.refreshAvailability()
                guard self.isCurrent(currentGeneration, cancellationID) else { return }
                guard self.providerAvailability.availability(of: route.model) == .installed else {
                    let failure: any Error
                    if self.backendStatus == .connected {
                        failure = OllamaProviderError.modelMissing(route.model)
                    } else {
                        failure = EngineError.unavailable(engine: "Local Ollama")
                    }
                    self.finishGeneration(generation: currentGeneration, assistantMessageID: assistantMessage.id, error: failure)
                    return
                }
                self.startStream(text, route: route, generation: currentGeneration,
                                 cancellationID: cancellationID, messageID: assistantMessage.id, voiceTurn: voiceTurn)
            }
            return
        }
        startStream(text, route: route, generation: currentGeneration, cancellationID: cancellationID, messageID: assistantMessage.id, voiceTurn: voiceTurn)
    }

    private func startStream(_ text: String, route: ModelConfiguration, generation currentGeneration: UInt64,
                             cancellationID: CancellationID, messageID: UUID, voiceTurn: Bool = false) {
        guard let conversationIndex = conversationIndex(activeConversationID) else { return }
        let automatic = NativePreferenceStore().loadAmbient().automaticMemory
        let recallable = memories.filter { item in
            item.tier == .longTerm && (automatic || approvedNotes.contains(item.id))
        }
        let approved = route.usesGemini ? [] : MemoryRelevance.recall(query: text, items: recallable)
        let context = ChatContext(history: Array(conversations[conversationIndex].messages.dropLast(2).suffix(40)),
            query: text, approved: approved, options: performanceProfile.options)
        recalledTitles = context.sources.map(\.title)
        lastRoutedModel = route.model
        let ambient = NativePreferenceStore().loadAmbient()
        let identity = JarvisAbilities.text(control: computerControlEnabledPreference, seesScreen: !route.usesGemini || ambient.cloudPersonalContext) + "\nAnswer naturally and briefly, in the user's language."
        let messages = Array(context.messages.dropLast()) + [.init(role: .user, content: context.messages.last?.content ?? text)]
        let request = ModelRequest(configuration: route, messages: messages,
                                   options: performanceProfile.options, keepAlive: "24h", think: false,
                                   system: identity + (voiceTurn ? " This is a spoken conversation. Start with the direct answer; keep it short when the request permits, and elaborate only when necessary." : ""))
        let provider: any ModelProvider = route.usesGemini ? GeminiProvider() : self.provider
        generationTask = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let stream = await provider.streamChat(request)
            await self?.consume(stream, generation: currentGeneration, cancellationID: cancellationID, assistantMessageID: messageID)
        }
    }

    public func stopGeneration() {
        guard isGenerating else { return }
        cancelActiveGeneration(incrementGeneration: true)
        if assistantState == .thinking || assistantState == .speaking { transitionAssistantState(to: .idle) }
    }

    private func runComputerCapability(
        text: String,
        preview: Bool,
        intent: ClassifiedIntent,
        generation: UInt64,
        cancellationID: CancellationID,
        assistantMessageID: UUID
    ) async {
        guard isCurrent(generation, cancellationID) else { return }
        updateMessage(assistantMessageID, generation: generation) {
            $0.content = AutonomyChatPresenter.progressLine(.understanding, detail: intent.reason)
        }
        let allowExecution = computerControlEnabledPreference && !preview
        let orch = sharedAutonomyOrchestrator()
        updateMessage(assistantMessageID, generation: generation) {
            $0.content = AutonomyChatPresenter.progressLine(.planning, detail: "")
        }
        if let commands = CompoundDesktopRequest.commands(for: text) {
            var aggregate = AutonomyTaskProgress(goal: text, phase: .planning, statusMessage: "Validated \(commands.count) app activations.")
            autonomyMessageID = assistantMessageID
            autonomyConversationID = activeConversationID
            for (index, command) in commands.enumerated() {
                guard isCurrent(generation, cancellationID), !Task.isCancelled, !emergencyStopped else { return }
                aggregate.phase = .executing
                aggregate.statusMessage = "Step \(index + 1) of \(commands.count) · \(command)"
                autonomyProgress = aggregate
                let result = await orch.start(goal: command, allowExecution: allowExecution)
                guard isCurrent(generation, cancellationID), !Task.isCancelled else { return }
                aggregate.actions.append(contentsOf: result.actions)
                aggregate.metrics.actionsAttempted += result.metrics.actionsAttempted
                aggregate.metrics.actionsVerified += result.metrics.actionsVerified
                aggregate.perception = result.perception
                if result.needsApproval {
                    await orch.cancel(taskID: result.id)
                    aggregate.phase = .failed
                    aggregate.statusMessage = "Unexpected approval requirement. Remaining steps were not executed."
                    break
                }
                if result.phase != .completed {
                    aggregate.phase = result.phase; aggregate.statusMessage = "Step \(index + 1) stopped: " + result.statusMessage
                    break
                }
                aggregate.phase = .completed
                aggregate.statusMessage = allowExecution ? "Verified \(index + 1) of \(commands.count) app activations." : "Preview: \(index + 1) of \(commands.count) app plans checked. No input sent."
                if allowExecution && !result.actions.allSatisfy({ $0.verified == true && $0.status == .succeeded }) {
                    aggregate.phase = .failed; aggregate.statusMessage = "Could not verify every action in step \(index + 1). Remaining steps were stopped."
                    break
                }
                autonomyProgress = aggregate
            }
            autonomyProgress = aggregate
            finishComputerReply(generation: generation, cancellationID: cancellationID, assistantMessageID: assistantMessageID,
                content: aggregate.statusMessage + "\n" + aggregate.actions.map { "• " + $0.description + " — " + $0.status.rawValue }.joined(separator: "\n"),
                failed: aggregate.phase != .completed)
            return
        }
        // Exact app activation and reviewed AX buttons retain the existing trust boundary.
        // Ambiguous goals instead get a bounded semantic plan, not a one-command rejection.
        let simple = intent.intent == .screenObservation || (intent.isLowRisk && intent.suggestedBundleID != nil) ||
            intent.goalSummary.hasPrefix("click ") || intent.goalSummary.hasPrefix("press ")
        if !simple && DesktopGoalPlan.permitsPlanning(text) {
            await runSemanticDesktopGoal(text, allowExecution: allowExecution, generation: generation,
                cancellationID: cancellationID, assistantMessageID: assistantMessageID)
            return
        }
        let progress = await orch.start(goal: text, allowExecution: allowExecution, classified: intent)
        guard isCurrent(generation, cancellationID) else { return }
        autonomyMessageID = assistantMessageID
        autonomyConversationID = activeConversationID
        autonomyProgress = progress
        if progress.needsApproval {
            Task { [weak self, orch] in
                try? await Task.sleep(for: .seconds(30))
                guard let self, self.autonomyProgress?.id == progress.id,
                      self.autonomyProgress?.needsApproval == true else { return }
                await orch.cancel(taskID: progress.id)
                guard self.autonomyProgress?.id == progress.id else { return }
                self.autonomyProgress?.needsApproval = false
                self.autonomyProgress?.phase = .cancelled
                self.autonomyProgress?.statusMessage = "Approval expired. Run again to review."
            }
        }
        var reply = AutonomyChatPresenter.finalMessage(for: progress, intent: intent)
        if !computerControlEnabledPreference && intent.intent == .computerControl && progress.phase == .completed {
            reply = "Computer control is disabled, so I only planned this. Enable it in the chat controls to allow execution.\n\n" + reply
        }
        finishComputerReply(generation: generation, cancellationID: cancellationID, assistantMessageID: assistantMessageID, content: reply, failed: progress.phase == .failed || progress.phase == .cancelled)
    }

    private func runSemanticDesktopGoal(_ goal: String, allowExecution: Bool, generation: UInt64,
                                        cancellationID: CancellationID, assistantMessageID: UUID) async {
        var progress = AutonomyTaskProgress(goal: goal, phase: .planning, statusMessage: "Finding the best way to do this…")
        autonomyMessageID = assistantMessageID
        autonomyConversationID = activeConversationID
        autonomyProgress = progress
        var replies: [String] = []
        do {
            let route: any ModelProvider = configuration.usesGemini ? GeminiProvider() : provider
            let plan = try await DesktopGoalPlanner.plan(goal, configuration: configuration, provider: route)
            guard isCurrent(generation, cancellationID), !Task.isCancelled else { return }
            if plan.steps.isEmpty {
                progress.phase = .failed; progress.statusMessage = plan.clarification ?? "I need more information."
            } else if !allowExecution {
                progress.phase = .completed
                progress.statusMessage = "Here’s my plan: " + plan.steps.map(\.description).joined(separator: "; ") + ". Enable computer control to let me do it."
            } else {
                for step in plan.steps {
                    guard isCurrent(generation, cancellationID), !Task.isCancelled, !emergencyStopped,
                          computerControlEnabledPreference else { return }
                    progress.phase = .executing; progress.statusMessage = step.description + "…"
                    autonomyProgress = progress
                    updateMessage(assistantMessageID, generation: generation) { $0.content = progress.statusMessage }
                    if step.kind == .openApp {
                        let result = await orchestrator.start(goal: "Open " + step.target, allowExecution: true)
                        guard isCurrent(generation, cancellationID), !Task.isCancelled else { return }
                        progress.actions += result.actions
                        progress.metrics.actionsAttempted += result.metrics.actionsAttempted
                        progress.metrics.actionsVerified += result.metrics.actionsVerified
                        if result.needsApproval { await orchestrator.cancel(taskID: result.id) }
                        guard result.phase == .completed, result.actions.allSatisfy({ $0.verified == true }) else {
                            throw ComputerControlError.executionFailed(result.statusMessage)
                        }
                        replies.append("Opened " + step.target + ".")
                    } else {
                        var action = ComputerAction(kind: step.kind == .draw ? .draw : .openURL, description: step.description,
                            expectedOutcome: "Browser accepts the request", status: .running)
                        progress.actions.append(action); progress.metrics.actionsAttempted += 1; autonomyProgress = progress
                        do {
                            try await DesktopGoalPlanner.open(step, goal: goal)
                            guard isCurrent(generation, cancellationID), !Task.isCancelled else { return }
                            // OS acceptance is not page-content verification.
                            action.status = .unverified; action.verified = false
                            progress.actions[progress.actions.count - 1] = action
                            switch step.kind {
                            case .draw: replies.append("I created an original drawing of " + step.target + " and sent it to your browser in a local canvas.")
                            case .searchWeb: replies.append("I sent Google a search for " + step.target + ".")
                            case .searchVideo: replies.append("I sent YouTube a search for " + step.target + ".")
                            case .openSite: replies.append("I asked your browser to open " + step.target + ".")
                            case .openApp: break
                            }
                        } catch {
                            action.status = .failed; action.errorMessage = error.localizedDescription
                            progress.actions[progress.actions.count - 1] = action
                            throw error
                        }
                    }
                }
                progress.phase = .completed
                progress.statusMessage = replies.joined(separator: "\n") + (progress.actions.contains { $0.kind == .openURL || $0.kind == .draw } ? "\nI can confirm the browser accepted the request, not that the page finished loading." : "")
            }
        } catch {
            guard isCurrent(generation, cancellationID), !Task.isCancelled else { return }
            progress.phase = .failed
            progress.statusMessage = (replies.isEmpty ? "" : replies.joined(separator: "\n") + "\n") + error.localizedDescription
        }
        guard isCurrent(generation, cancellationID), !Task.isCancelled else { return }
        autonomyProgress = progress
        finishComputerReply(generation: generation, cancellationID: cancellationID, assistantMessageID: assistantMessageID,
                            content: progress.statusMessage, failed: progress.phase != .completed)
    }

    private func handleAutonomyApproval(
        generation: UInt64,
        cancellationID: CancellationID,
        assistantMessageID: UUID
    ) async {
        guard isCurrent(generation, cancellationID) else { return }
        guard computerControlEnabledPreference, !emergencyStopped, autonomyProgress?.needsApproval == true, let id = autonomyProgress?.id else {
            finishComputerReply(generation: generation, cancellationID: cancellationID, assistantMessageID: assistantMessageID, content: "There is no pending computer-control task to approve.", failed: false)
            return
        }
        let orch = sharedAutonomyOrchestrator()
        autonomyProgress?.needsApproval = false
        await orch.approve(taskID: id)
        let progress = await orch.progress(id: id)
        guard isCurrent(generation, cancellationID) else { return }
        autonomyMessageID = assistantMessageID
        autonomyConversationID = activeConversationID
        autonomyProgress = progress
        let intent = IntentClassifier.classify(progress?.goal ?? "")
        let reply = AutonomyChatPresenter.finalMessage(for: progress ?? AutonomyTaskProgress(goal: "", phase: .failed, statusMessage: "Missing task"), intent: intent)
        finishComputerReply(generation: generation, cancellationID: cancellationID, assistantMessageID: assistantMessageID, content: reply, failed: progress?.phase == .failed || progress?.phase == .cancelled)
    }

    private func finishComputerReply(
        generation: UInt64,
        cancellationID: CancellationID,
        assistantMessageID: UUID,
        content: String,
        failed: Bool
    ) {
        guard isCurrent(generation, cancellationID) else { return }
        sampleElapsed()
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
        record("Computer", detail: autonomyProgress?.phase.rawValue)
        transitionAssistantState(to: failed ? .error : .idle)
        if let conversationIndex = conversationIndex(activeConversationID) {
            let conversation = conversations[conversationIndex]
            persist(conversation)
        }
    }

    private func discardPendingApproval() {
        guard let task = autonomyProgress, task.needsApproval else { return }
        autonomyProgress = nil
        Task { [orchestrator] in await orchestrator.cancel(taskID: task.id) }
    }

    public func resetEmergencyStop() async {
        await orchestrator.clearEmergencyStop()
        emergencyStopped = false
        record("Computer stop reset")
    }

    public func emergencyStopComputerControl() async {
        emergencyStopped = true
        stopGeneration()
        record("Emergency stop")
        let orch = sharedAutonomyOrchestrator()
        await orch.requestEmergencyStop()
        if let id = autonomyProgress?.id { autonomyProgress = await orch.progress(id: id) }
    }

    public func setComputerControlEnabled(_ enabled: Bool) {
        if !enabled {
            discardPendingApproval()
            stopGeneration()
            Task { await emergencyStopComputerControl() }
        }
        computerControlEnabledPreference = enabled
        UserDefaults.standard.set(enabled, forKey: "jarvis.computerControlEnabled")
    }

    public func refreshLiveViewStatus() async {
        liveViewStatus = await liveViewService.currentStatus()
        liveViewError = liveViewStatus.lastError
    }

    public func startLiveView(target: LiveViewTarget) async {
        liveViewError = nil
        do {
            await liveViewService.setVisionModel("Apple Vision")
            try await liveViewService.start(target: target)
            await refreshLiveViewStatus()
        } catch {
            liveViewError = error.localizedDescription
            await refreshLiveViewStatus()
        }
    }

    public func pauseLiveView() async { await liveViewService.pause(); await refreshLiveViewStatus() }
    public func resumeLiveView() async { await liveViewService.resume(); await refreshLiveViewStatus() }
    public func stopLiveView() async { await liveViewService.stop(); await refreshLiveViewStatus() }
    public func captureLiveViewOnce() async { await liveViewService.captureOnce(); await refreshLiveViewStatus() }

    public func listLiveViewTargets() async -> [LiveViewTarget] {
        do { return try await liveViewService.listTargets() }
        catch { liveViewError = error.localizedDescription; return [] }
    }

    public func runIntelligenceGoal(_ statement: String, useLiveObservation: Bool = false) async {
        liveViewError = nil
        do {
            var observation: ObservationRecord?
            if useLiveObservation {
                await refreshLiveViewStatus()
                if let screen = liveViewStatus.lastObservation {
                    observation = Self.makeObservationRecord(from: screen)
                }
            }
            intelligenceTask = try await intelligencePipeline.run(goalStatement: statement, simulatedObservation: observation)
        } catch { lastError = error.localizedDescription }
    }

    public func cancelIntelligenceTask() async {
        guard let id = intelligenceTask?.id else { return }
        await intelligencePipeline.cancel(taskID: id)
        intelligenceTask = await intelligencePipeline.taskState(id: id)
    }

    public func worldModelSnapshot() async -> WorldSnapshot { await worldModel.snapshot() }

    private static func makeObservationRecord(from screen: ScreenObservation) -> ObservationRecord {
        var notes: [String] = []
        if let summary = screen.summary { notes.append(summary) }
        if let app = screen.detectedAppName { notes.append("Application: \(app)") }
        if let title = screen.detectedWindowTitle { notes.append("Window: \(title)") }
        notes.append("contentHash=\(screen.contentHash)")
        return ObservationRecord(stepID: UUID(), notes: notes)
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
                if !chunk.content.isEmpty {
                    if firstTokenAt == nil && !chunk.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        firstTokenAt = .now
                        if let submittedAt {
                            liveTimeToFirstTokenSeconds = Self.seconds(from: ContinuousClock.now - submittedAt)
                        }
                    }
                    pendingContent += chunk.content
                    updateMessage(assistantMessageID, generation: generation) {
                        $0.content = pendingContent
                        $0.status = .streaming
                    }
                }
                if chunk.isFinal {
                    finishGeneration(generation: generation, assistantMessageID: assistantMessageID, error: nil, metrics: chunk.metrics)
                    return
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

    private func finishGeneration(
        generation: UInt64, assistantMessageID: UUID, error: Error?, metrics: GenerationMetrics? = nil
    ) {
        guard generationCount == generation, activeAssistantMessageID == assistantMessageID else { return }
        sampleElapsed()
        let empty = pendingContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let failure = error?.localizedDescription ?? (empty ? "The model returned an empty response." : nil)
        if let network = error as? URLError,
           [.cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .notConnectedToInternet,
            .dnsLookupFailed, .timedOut].contains(network.code) {
            availabilityGeneration &+= 1
            backendStatus = .disconnected
            providerAvailability = ProviderAvailability(backendStatus: .disconnected, errorMessage: failure)
            modelAvailability = .unknown
        } else if let providerError = error as? OllamaProviderError,
                  case .modelMissing(let name) = providerError, name == configuration.model {
            modelAvailability = .missing
        }
        updateMessage(assistantMessageID, generation: generation) {
            $0.content = empty ? "" : pendingContent
            $0.errorMessage = failure
            $0.status = failure == nil ? .complete : .failed
            $0.responseDurationSeconds = liveElapsedSeconds
            $0.timeToFirstTokenSeconds = liveTimeToFirstTokenSeconds
            $0.tokensPerSecond = metrics?.tokensPerSecond
            $0.modelLoadDurationSeconds = metrics?.loadDurationSeconds
        }
        record(failure == nil ? "Response completed" : "Response failed", detail: String(format: "%.2f s", liveElapsedSeconds))
        lastError = failure
        transitionAssistantState(to: failure == nil ? .idle : .error)
        isGenerating = false
        stopTimer()
        activeCancellationID = nil
        activeAssistantMessageID = nil
        generationTask = nil
        pendingContent = ""
        if let activeConversation { persist(activeConversation) }
    }

    private func sampleElapsed() {
        if let submittedAt { liveElapsedSeconds = Self.seconds(from: ContinuousClock.now - submittedAt) }
    }

    private func flushPending(generation: UInt64, cancellationID: CancellationID) {
        guard let activeAssistantMessageID, isCurrent(generation, cancellationID) else { return }
        if !pendingContent.isEmpty {
            updateMessage(activeAssistantMessageID, generation: generation) { $0.content = pendingContent }
        }
    }

    private func startTimer() {
        stopTimer()
        timerTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.sampleElapsed()
            }
        }
    }

    private func stopTimer() { timerTask?.cancel(); timerTask = nil }

    private func cancelActiveGeneration(incrementGeneration: Bool, keepThinking: Bool = false) {
        if let cancellationID = activeCancellationID {
            record("Response stopped")
            flushPending(generation: generationCount, cancellationID: cancellationID)
            if let submittedAt { liveElapsedSeconds = Self.seconds(from: ContinuousClock.now - submittedAt) }
            if let activeAssistantMessageID {
                updateMessage(activeAssistantMessageID, generation: generationCount) {
                    $0.status = .cancelled
                    $0.responseDurationSeconds = liveElapsedSeconds
                    $0.timeToFirstTokenSeconds = liveTimeToFirstTokenSeconds
                }
            }
            if let activeConversation { persist(activeConversation) }
        }
        if incrementGeneration { generationCount &+= 1 }
        generationTask?.cancel()
        generationTask = nil
        activeCancellationID = nil
        activeAssistantMessageID = nil
        pendingContent = ""
        isGenerating = false
        stopTimer()
        submittedAt = nil
        firstTokenAt = nil
        if !keepThinking, assistantState == .thinking { transitionAssistantState(to: .idle) }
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

    private func updateMessage(_ id: UUID, generation: UInt64?, update: (inout ConversationMessage) -> Void) {
        if let generation, generationCount != generation { return }
        guard let conversationIndex = conversationIndex(activeConversationID),
              let messageIndex = conversations[conversationIndex].messages.firstIndex(where: { $0.id == id }) else { return }
        update(&conversations[conversationIndex].messages[messageIndex])
        conversations[conversationIndex].updatedAt = .now
    }

    private static func seconds(from duration: ContinuousClock.Duration) -> Double {
        let comps = duration.components
        return Double(comps.seconds) + Double(comps.attoseconds) / 1e18
    }
}
