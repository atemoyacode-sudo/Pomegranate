import Foundation
import Observation

enum OllamaConnectionState: Equatable {
    case disconnected
    case connecting
    case connected
}

@MainActor
@Observable
final class OllamaSession {
    private static let systemPrompt = """
    Return only JSON matching the requested schema.
    Keep response to one short sentence in the user's language unless they ask for more.
    Do not include breath, sigh, gasp, whisper, mouth-noise, or nonverbal performance tags.
    """

    private(set) var connectionState: OllamaConnectionState = .disconnected
    private(set) var isLoading = false
    private(set) var models: [OllamaModel] = []
    private(set) var responseText = ""
    private(set) var responseSpeech = OllamaSpeechMetadata.fallback
    private(set) var errorMessage: String?
    var selectedModel: String?

    private let client: OllamaClient
    private var conversation: [OllamaChatMessage] = []

    init(client: OllamaClient) {
        self.client = client
    }

    convenience init() {
        self.init(client: OllamaClient())
    }

    var endpoint: URL {
        client.endpoint
    }

    func connect() async {
        connectionState = .connecting
        errorMessage = nil

        do {
            let availableModels = try await client.models()
            models = availableModels
            selectedModel = selectedModel.flatMap { selected in
                availableModels.contains(where: { $0.name == selected }) ? selected : nil
            } ?? availableModels.first?.name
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

    func send(_ prompt: String, to core: HesitateCore) async {
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPrompt.isEmpty, !isLoading else {
            return
        }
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
        let requestMessages = [
            OllamaChatMessage(role: .system, content: Self.systemPrompt)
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

    private func userFacingMessage(for error: Error) -> String {
        if let localizedError = error as? LocalizedError,
           let description = localizedError.errorDescription {
            return description
        }
        return error.localizedDescription
    }
}
