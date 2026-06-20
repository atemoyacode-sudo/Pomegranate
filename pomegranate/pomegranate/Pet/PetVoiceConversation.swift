import Foundation
import Observation
import os

enum PetVoicePhase: Equatable {
    case idle
    case listening
    case thinking
    case speaking
    case failed

    var label: String {
        switch self {
        case .idle:
            "Click to talk"
        case .listening:
            "Listening... click again when finished"
        case .thinking:
            "Thinking..."
        case .speaking:
            "Replying..."
        case .failed:
            "Click to try again"
        }
    }
}

@MainActor
@Observable
final class PetVoiceConversation {
    private static let logger = Logger(subsystem: "dev.pomegranate.prototype", category: "PetVoice")

    private(set) var phase: PetVoicePhase = .idle
    private(set) var transcript = ""
    private(set) var responseText = ""
    private(set) var errorMessage: String?
    private(set) var generationStatus = ""

    let core = HesitateCore()

    private let speechInput = SpeechInputEngine()
    private let ollama = OllamaSession()
    private let speechOutput: PetSpeechOutput
    private var interactionTask: Task<Void, Never>?

    init(officialCharacterID: String? = nil) {
        speechOutput = PetSpeechOutput(
            voiceProfile: PetVoiceProfile.resolvedProfile(for: officialCharacterID)
        )
    }

    var caption: String {
        if phase == .failed, let errorMessage {
            return errorMessage
        }
        if phase == .speaking, !responseText.isEmpty {
            return responseText
        }
        if phase == .listening, !speechInput.transcript.isEmpty {
            return "“\(speechInput.transcript)”"
        }
        if phase == .listening, speechInput.state == .requestingPermission {
            return "Preparing \(speechInput.activeMicrophoneName.isEmpty ? "microphone" : speechInput.activeMicrophoneName)..."
        }
        if phase == .thinking, !transcript.isEmpty {
            return "Generating reply for “\(transcript)”"
        }
        return phase.label
    }

    var isActive: Bool {
        phase != .idle && phase != .failed
    }

    var isListening: Bool {
        phase == .listening
    }

    var isSpeaking: Bool {
        phase == .speaking && speechOutput.isSpeaking
    }

    var listeningLevel: Double {
        phase == .listening ? speechInput.audioLevel : 0
    }

    var recognitionBackend: SpeechRecognitionBackend {
        speechInput.recognitionBackend
    }

    var responseSegments: [String] {
        speechOutput.segments
    }

    var currentResponseSegmentIndex: Int {
        speechOutput.currentSegmentIndex
    }

    var hasResponse: Bool {
        !responseSegments.isEmpty
    }

    var responseEmotion: OllamaSpeechEmotion {
        ollama.responseSpeech.emotion
    }

    var responseEmotionIntensity: Double {
        ollama.responseSpeech.intensity
    }

    var isUsingNeuralVoice: Bool {
        speechOutput.isUsingNeuralVoice
    }

    var canAcceptTextInput: Bool {
        phase != .listening
    }

    var canStopResponseGeneration: Bool {
        phase == .thinking
    }

    func toggle() {
        switch phase {
        case .idle, .failed:
            beginListening()
        case .listening:
            finishListening()
        case .speaking:
            speechOutput.stop()
            beginListening()
        case .thinking:
            stopResponseGeneration()
        }
    }

    func submitText(_ text: String) {
        let typedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typedText.isEmpty, canAcceptTextInput else {
            return
        }

        interactionTask?.cancel()
        speechInput.cancel()
        speechOutput.stop()
        interactionTask = Task {
            await submitPrompt(typedText, emptyInputMessage: "Type something first.")
        }
    }

    func stopResponseGeneration() {
        interactionTask?.cancel()
        interactionTask = nil
        speechInput.cancel()
        speechOutput.stop()
        phase = .idle
        errorMessage = nil
        generationStatus = ""
        core.request(.idle)
    }

    func cancel() {
        interactionTask?.cancel()
        interactionTask = nil
        speechInput.cancel()
        speechOutput.stop()
        core.request(.idle)
        phase = .idle
        transcript = ""
        responseText = ""
        errorMessage = nil
        generationStatus = ""
    }

    private func beginListening() {
        interactionTask?.cancel()
        speechOutput.stop()
        let startedAt = Date()
        Self.logger.info("Voice interaction started")
        phase = .listening
        transcript = ""
        responseText = ""
        errorMessage = nil
        generationStatus = ""
        core.request(.listening)

        interactionTask = Task {
            let speechStart = Date()
            await speechInput.start(locale: preferredRecognitionLocale)
            Self.logger.info(
                "Speech input start finished in \(Date().timeIntervalSince(speechStart), format: .fixed(precision: 2))s; backend=\(String(describing: self.speechInput.recognitionBackend), privacy: .public)"
            )
            guard !Task.isCancelled else {
                return
            }

            if let inputError = speechInput.errorMessage {
                fail(inputError)
                return
            }

            while phase == .listening,
                  speechInput.state != .idle,
                  speechInput.state != .failed,
                  !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
            }

            guard !Task.isCancelled, phase == .listening else {
                return
            }

            if let inputError = speechInput.errorMessage {
                fail(inputError)
            } else {
                Self.logger.info(
                    "Speech input finalized in \(Date().timeIntervalSince(startedAt), format: .fixed(precision: 2))s; transcriptChars=\(self.speechInput.transcript.count)"
                )
                await submitPrompt(
                    speechInput.transcript,
                    emptyInputMessage: "I couldn't hear that. Click to try again."
                )
            }
        }
    }

    private func finishListening() {
        guard phase == .listening else {
            return
        }
        guard speechInput.state != .requestingPermission else {
            return
        }

        interactionTask?.cancel()
        interactionTask = Task {
            let stopStart = Date()
            let recognizedText = await speechInput.stop()
            Self.logger.info(
                "Manual speech stop returned in \(Date().timeIntervalSince(stopStart), format: .fixed(precision: 2))s; transcriptChars=\(recognizedText.count)"
            )
            guard !Task.isCancelled else {
                return
            }

            await submitPrompt(
                recognizedText,
                emptyInputMessage: "I couldn't hear that. Click to try again."
            )
        }
    }

    private func submitPrompt(_ text: String, emptyInputMessage: String) async {
        let prompt = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else {
            fail(emptyInputMessage)
            return
        }

        transcript = prompt
        responseText = ""
        errorMessage = nil
        phase = .thinking
        generationStatus = "Preparing your message..."
        core.request(.thinking)
        let submitStartedAt = Date()
        Self.logger.info("Submitting prompt to Pome; chars=\(prompt.count)")

        if ollama.connectionState != .connected || ollama.selectedModel == nil {
            generationStatus = "Connecting to Ollama..."
            let connectStartedAt = Date()
            await ollama.connect()
            Self.logger.info(
                "Ollama connect finished in \(Date().timeIntervalSince(connectStartedAt), format: .fixed(precision: 2))s"
            )
        }
        guard !Task.isCancelled else {
            return
        }

        guard ollama.selectedModel != nil else {
            fail(ollama.errorMessage ?? "Start Ollama and install a model first.")
            return
        }

        generationStatus = "Generating a reply..."
        let ollamaStartedAt = Date()
        await ollama.send(prompt, to: core)
        guard !Task.isCancelled else {
            return
        }
        Self.logger.info(
            "Ollama chat finished in \(Date().timeIntervalSince(ollamaStartedAt), format: .fixed(precision: 2))s"
        )

        if let ollamaError = ollama.errorMessage {
            fail(ollamaError)
            return
        }

        let reply = ollama.responseText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reply.isEmpty else {
            fail("Ollama returned an empty reply.")
            return
        }

        responseText = reply
        generationStatus = ""
        phase = .speaking
        let speechStartedAt = Date()
        speechOutput.speak(reply, speech: ollama.responseSpeech) { [weak self] in
            guard let self else {
                return
            }
            Self.logger.info(
                "Pome response completed in \(Date().timeIntervalSince(submitStartedAt), format: .fixed(precision: 2))s; speechDuration=\(Date().timeIntervalSince(speechStartedAt), format: .fixed(precision: 2))s"
            )
            self.phase = .idle
            self.core.request(.idle)
        }
    }

    private func fail(_ message: String) {
        speechInput.cancel()
        speechOutput.stop()
        errorMessage = message
        generationStatus = ""
        phase = .failed
        core.request(.idle)
    }

    private var preferredRecognitionLocale: Locale {
        let preferredLanguage = Locale.preferredLanguages.first ?? Locale.current.identifier
        return Locale(identifier: preferredLanguage)
    }
}
