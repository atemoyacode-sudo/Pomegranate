import Foundation
import Observation

enum OllamaConnectionState: Equatable {
    case disconnected
    case connecting
    case connected
}

enum OllamaModelSelectionStore {
    private static let key = "Pomegranate.Ollama.SelectedModel"

    static var selectedModel: String? {
        get { UserDefaults.standard.string(forKey: key) }
        set {
            if let newValue, !newValue.isEmpty {
                UserDefaults.standard.set(newValue, forKey: key)
            } else {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
    }
}

@MainActor
@Observable
final class OllamaSession {
    private static let systemPrompt = """
    Return only JSON matching the requested schema.
    Keep response to one short sentence in the user's language unless they ask for more.
    Do not include breath, sigh, gasp, whisper, mouth-noise, or nonverbal performance tags.
    """

    /// System prompt used only by `sendStreaming(...)`. Plain text (no JSON) so the streamed
    /// tokens can be sentence-split and spoken immediately; motion/TTS metadata falls back to
    /// defaults for this path, matching how a broken/plain reply is already treated in
    /// `OllamaResponseParser.parse(_:fallback:)`.
    private static let streamingSystemPrompt = """
    Reply in plain prose only. Do not use JSON, markdown, or code fences.
    Keep response to one short sentence in the user's language unless they ask for more.
    Do not include breath, sigh, gasp, whisper, mouth-noise, or nonverbal performance tags.
    """

    private(set) var connectionState: OllamaConnectionState = .disconnected
    private(set) var isLoading = false
    private(set) var models: [OllamaModel] = []
    private(set) var responseText = ""
    private(set) var responseSpeech = OllamaSpeechMetadata.fallback
    private(set) var errorMessage: String?
    var selectedModel: String? {
        didSet {
            guard selectedModel != oldValue else { return }
            OllamaModelSelectionStore.selectedModel = selectedModel
        }
    }

    private let client: OllamaClient
    private var conversation: [OllamaChatMessage] = []

    init(client: OllamaClient) {
        self.client = client
        selectedModel = OllamaModelSelectionStore.selectedModel
    }

    convenience init() {
        self.init(client: OllamaClient())
    }

    var endpoint: URL {
        client.endpoint
    }

    static func resolvedModelName(
        availableModels: [OllamaModel],
        preferredModel: String?
    ) -> String? {
        preferredModel.flatMap { selected in
            availableModels.contains(where: { $0.name == selected }) ? selected : nil
        } ?? availableModels.first?.name
    }

    func connect() async {
        connectionState = .connecting
        errorMessage = nil

        do {
            let availableModels = try await client.models()
            models = availableModels
            let preferredModel = OllamaModelSelectionStore.selectedModel ?? selectedModel
            selectedModel = Self.resolvedModelName(
                availableModels: availableModels,
                preferredModel: preferredModel
            )
            connectionState = .connected

            if availableModels.isEmpty {
                errorMessage = OllamaClientError.noModels.localizedDescription
            }
        } catch {
            models = []
            connectionState = .disconnected
            errorMessage = userFacingMessage(for: error)
        }
    }

    func send(
        _ prompt: String,
        to core: HesitateCore,
        personalityInstruction: String? = nil
    ) async {
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPrompt.isEmpty else {
            return
        }
        do {
            try await waitUntilIdle()
        } catch {
            core.request(.idle)
            return
        }
        applyPersistedModelSelection()
        guard let selectedModel else {
            errorMessage = OllamaClientError.noSelectedModel.localizedDescription
            return
        }

        isLoading = true
        defer {
            isLoading = false
        }
        errorMessage = nil
        core.request(.thinking)

        let userMessage = OllamaChatMessage(role: .user, content: trimmedPrompt)
        let personality = personalityInstruction?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let personalityLine = personality.flatMap { value in
            value.isEmpty ? nil : "Character direction: \(value)"
        }
        let systemPrompt = [
            Self.systemPrompt,
            personalityLine
        ]
            .compactMap { $0 }
            .joined(separator: "\n")
        let requestMessages = [
            OllamaChatMessage(role: .system, content: systemPrompt)
        ] + conversation + [userMessage]

        do {
            let content = try await client.chat(model: selectedModel, messages: requestMessages)
            let reply = OllamaResponseParser.parse(content)

            responseText = reply.text
            responseSpeech = reply.speech
            conversation.append(userMessage)
            conversation.append(
                OllamaChatMessage(
                    role: .assistant,
                    content: responseText
                )
            )
            trimConversation()
            core.request(reply.motionState)
            connectionState = .connected
        } catch is CancellationError {
            errorMessage = nil
            core.request(.idle)
        } catch {
            errorMessage = userFacingMessage(for: error)
            core.request(.idle)
        }
    }

    /// Pipelined variant of `send(...)`: streams plain-text tokens from Ollama and invokes
    /// `onSentence` as soon as each complete sentence is available, so the caller can start
    /// text-to-speech before the full reply has finished generating. Throws on any failure
    /// (connection, decode, cancellation) instead of setting `errorMessage`, so the caller can
    /// safely fall back to the non-streaming `send(...)` path without leaving stray state behind.
    ///
    /// On success, `responseText`/`responseSpeech`/`conversation` are updated the same way as
    /// `send(...)`, except `responseSpeech` always falls back to `.fallback` because this path
    /// never receives structured `tts` metadata (the model is asked for plain prose only).
    func sendStreaming(
        _ prompt: String,
        to core: HesitateCore,
        personalityInstruction: String? = nil,
        onSentence: @escaping (String) -> Void
    ) async throws {
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPrompt.isEmpty else { throw OllamaClientError.emptyResponse }
        try await waitUntilIdle()
        applyPersistedModelSelection()
        guard let selectedModel else {
            throw OllamaClientError.noSelectedModel
        }

        isLoading = true
        defer {
            isLoading = false
        }
        errorMessage = nil
        core.request(.thinking)

        let userMessage = OllamaChatMessage(role: .user, content: trimmedPrompt)
        let personality = personalityInstruction?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let personalityLine = personality.flatMap { value in
            value.isEmpty ? nil : "Character direction: \(value)"
        }
        let systemPrompt = [
            Self.streamingSystemPrompt,
            personalityLine
        ]
            .compactMap { $0 }
            .joined(separator: "\n")
        let requestMessages = [
            OllamaChatMessage(role: .system, content: systemPrompt)
        ] + conversation + [userMessage]

        var extractor = OllamaStreamingSentenceExtractor()
        let content = try await client.chatStream(
            model: selectedModel,
            messages: requestMessages
        ) { delta in
            for sentence in extractor.append(delta) {
                onSentence(sentence)
            }
        }
        try Task.checkCancellation()

        let trimmedContent = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedContent.isEmpty else {
            throw OllamaClientError.emptyResponse
        }
        if let remainder = extractor.flushRemainder() {
            onSentence(remainder)
        }
        responseText = trimmedContent
        responseSpeech = .fallback
        conversation.append(userMessage)
        conversation.append(OllamaChatMessage(role: .assistant, content: trimmedContent))
        trimConversation()
        connectionState = .connected
    }

    func clearConversation() {
        conversation = []
        responseText = ""
        responseSpeech = .fallback
        errorMessage = nil
    }

    private func trimConversation() {
        let maximumMessages = 4
        if conversation.count > maximumMessages {
            conversation.removeFirst(conversation.count - maximumMessages)
        }
    }

    private func waitUntilIdle() async throws {
        while isLoading {
            try Task.checkCancellation()
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func applyPersistedModelSelection() {
        guard let preferredModel = OllamaModelSelectionStore.selectedModel,
              models.contains(where: { $0.name == preferredModel }) else {
            return
        }
        selectedModel = preferredModel
    }

    private func userFacingMessage(for error: Error) -> String {
        if let localizedError = error as? LocalizedError,
           let description = localizedError.errorDescription {
            return description
        }
        return error.localizedDescription
    }
}
