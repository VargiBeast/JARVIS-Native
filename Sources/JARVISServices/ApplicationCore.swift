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
    @Published public var configuration: ModelConfiguration
    @Published public var performanceProfile: PerformanceProfile = .balanced

    private let provider: any ModelProvider
    private var generationCount: UInt64 = 0
    private var availabilityGeneration: UInt64 = 0
    private var activeCancellationID: CancellationID?
    private var activeAssistantMessageID: UUID?
    private var generationTask: Task<Void, Never>?
    private var pendingContent = ""

    public init(
        provider: any ModelProvider = OllamaProvider(),
        configuration: ModelConfiguration = ModelConfiguration()
    ) {
        let initialConversation = Conversation()
        conversations = [initialConversation]
        activeConversationID = initialConversation.id
        self.provider = provider
        self.configuration = configuration
    }

    public var activeConversation: Conversation? {
        conversations.first { $0.id == activeConversationID }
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

    private func append(
        _ content: String,
        to messageID: UUID,
        generation: UInt64,
        cancellationID: CancellationID
    ) {
        guard !content.isEmpty, isCurrent(generation, cancellationID) else { return }
        updateMessage(messageID, generation: generation) {
            $0.content += content
        }
    }

    private func flushPending(generation: UInt64, cancellationID: CancellationID) {
        guard isCurrent(generation, cancellationID), !pendingContent.isEmpty,
              let activeAssistantMessageID else {
            return
        }
        let content = pendingContent
        pendingContent = ""
        append(
            content,
            to: activeAssistantMessageID,
            generation: generation,
            cancellationID: cancellationID
        )
    }

    private func finishGeneration(
        generation: UInt64,
        assistantMessageID: UUID? = nil,
        error: any Error
    ) {
        guard generationCount == generation else { return }
        if let assistantMessageID {
            updateMessage(assistantMessageID, generation: generation) {
                $0.status = .failed
                $0.errorMessage = error.localizedDescription
            }
            lastError = error.localizedDescription
            if let providerError = error as? OllamaProviderError {
                switch providerError {
                case .modelMissing:
                    modelAvailability = .missing
                case .invalidResponse:
                    backendStatus = .unavailable
                case .httpStatus, .malformedStream, .server:
                    break
                }
            } else if error is URLError {
                backendStatus = .disconnected
                modelAvailability = .unknown
                providerAvailability = ProviderAvailability(
                    backendStatus: .disconnected,
                    errorMessage: error.localizedDescription
                )
            }
            if assistantState == .thinking {
                transitionAssistantState(to: .error)
            }
        }
        finishGeneration(generation: generation)
    }

    private func finishGeneration(generation: UInt64) {
        guard generationCount == generation else { return }
        generationTask = nil
        activeCancellationID = nil
        activeAssistantMessageID = nil
        pendingContent = ""
        isGenerating = false
        if assistantState == .thinking {
            transitionAssistantState(to: .idle)
        }
    }

    private func markCancelled(_ messageID: UUID, generation: UInt64) {
        updateMessage(messageID, generation: generation) {
            $0.status = .cancelled
        }
    }

    private func cancelActiveGeneration(incrementGeneration: Bool, keepThinking: Bool = false) {
        if let cancellationID = activeCancellationID {
            flushPending(generation: generationCount, cancellationID: cancellationID)
            if let activeAssistantMessageID {
                updateMessage(activeAssistantMessageID, generation: generationCount) {
                    $0.status = .cancelled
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
