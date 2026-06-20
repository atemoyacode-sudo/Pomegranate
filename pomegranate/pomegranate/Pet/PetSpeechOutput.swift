import AVFoundation
import Foundation
import Observation
import os

enum PetSpeechSegmenter {
    static func segments(
        from text: String,
        targetLength: Int? = nil,
        maximumLength: Int = 80
    ) -> [String] {
        let maximumLength = max(12, maximumLength)
        let targetLength = targetLength.map { min(max(8, $0), maximumLength) }
        let normalized = text
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !normalized.isEmpty else {
            return []
        }

        let sentenceEndings: Set<Character> = [".", "!", "?", "。", "！", "？"]
        let closingCharacters: Set<Character> = ["\"", "'", "”", "’", "」", "』", "）", ")", "]", "】"]
        var sentences: [String] = []
        var current = ""
        var justEndedSentence = false

        for index in normalized.indices {
            let character = normalized[index]
            if justEndedSentence, !closingCharacters.contains(character) {
                append(current, to: &sentences)
                current = ""
                justEndedSentence = false
            }

            current.append(character)
            if sentenceEndings.contains(character),
               isSentenceEnding(character, at: index, in: normalized) {
                justEndedSentence = true
            }
        }
        append(current, to: &sentences)

        return sentences.flatMap {
            splitLongSegment($0, targetLength: targetLength, maximumLength: maximumLength)
        }
    }

    private static func isSentenceEnding(
        _ character: Character,
        at index: String.Index,
        in text: String
    ) -> Bool {
        guard character == "." else {
            return true
        }

        let previousIndex: String.Index? =
            index > text.startIndex ? text.index(before: index) : nil
        let nextIndex = text.index(after: index)
        let isEmbeddedBetweenReadableCharacters =
            previousIndex.map { text[$0].isLetter || text[$0].isNumber } == true
            && nextIndex < text.endIndex
            && (text[nextIndex].isLetter || text[nextIndex].isNumber)
        return !isEmbeddedBetweenReadableCharacters
    }

    private static func splitLongSegment(
        _ segment: String,
        targetLength: Int?,
        maximumLength: Int
    ) -> [String] {
        var remainder = Array(segment)
        var result: [String] = []

        while remainder.count > maximumLength {
            let breakIndex = targetLength.flatMap {
                naturalBreakIndex(in: remainder, targetLength: $0, maximumLength: maximumLength)
            } ?? legacyBreakIndex(in: remainder, maximumLength: maximumLength)
            let splitIndex = breakIndex ?? maximumLength
            append(String(remainder[..<splitIndex]), to: &result)
            remainder.removeFirst(splitIndex)
            while remainder.first?.isWhitespace == true {
                remainder.removeFirst()
            }
        }

        append(String(remainder), to: &result)
        return result
    }

    private static func legacyBreakIndex(in characters: [Character], maximumLength: Int) -> Int? {
        let preferredBreaks: Set<Character> = [",", "，", "、", ";", "；", ":", "："]
        let searchEnd = min(maximumLength - 1, characters.count - 1)
        let minimumBreak = min(6, searchEnd)

        guard searchEnd >= minimumBreak else {
            return nil
        }

        for index in stride(from: searchEnd, through: minimumBreak, by: -1) {
            if preferredBreaks.contains(characters[index]) {
                return index + 1
            }
        }
        for index in stride(from: searchEnd, through: minimumBreak, by: -1)
        where characters[index].isWhitespace {
            return index
        }
        return nil
    }

    private static func naturalBreakIndex(
        in characters: [Character],
        targetLength: Int,
        maximumLength: Int
    ) -> Int? {
        let preferredBreaks: Set<Character> = [",", "，", "、", ";", "；", ":", "："]
        let japanesePhraseBreaks: Set<Character> = ["は", "が", "を", "に", "で", "と", "へ", "も"]
        let searchEnd = min(maximumLength - 1, characters.count - 1)
        let minimumBreak = min(6, searchEnd)
        var best: (index: Int, score: Int)?

        guard searchEnd >= minimumBreak else {
            return nil
        }

        func consider(_ candidate: Int, priority: Int) {
            guard candidate >= minimumBreak,
                  candidate < characters.count else {
                return
            }
            let score = abs(candidate - targetLength) + priority
            if score < (best?.score ?? Int.max) {
                best = (candidate, score)
            }
        }

        for index in minimumBreak...searchEnd {
            let character = characters[index]
            if preferredBreaks.contains(character) {
                consider(index + 1, priority: 0)
            } else if character.isWhitespace {
                consider(index, priority: 2)
            } else if japanesePhraseBreaks.contains(character) {
                consider(index + 1, priority: 4)
            }
        }

        return best?.index
    }

    private static func append(_ candidate: String, to segments: inout [String]) {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return
        }

        let hasReadableContent = trimmed.unicodeScalars.contains {
            CharacterSet.alphanumerics.contains($0)
                || CharacterSet(charactersIn: "\u{3040}-\u{30FF}\u{3400}-\u{9FFF}").contains($0)
        }
        if !hasReadableContent, !segments.isEmpty {
            segments[segments.count - 1].append(trimmed)
        } else {
            segments.append(trimmed)
        }
    }
}

@MainActor
@Observable
final class PetSpeechOutput: NSObject, AVSpeechSynthesizerDelegate {
    private static let logger = Logger(subsystem: "dev.pomegranate.prototype", category: "PetSpeech")

    private(set) var segments: [String] = []
    private(set) var currentSegmentIndex = 0
    private(set) var isSpeaking = false
    private(set) var isUsingNeuralVoice = false

    private let synthesizer = AVSpeechSynthesizer()
    private let neuralClient: NeuralSpeechClient
    private let voiceProfile: PetVoiceProfile
    private var completion: (() -> Void)?
    private var activeUtterance: AVSpeechUtterance?
    private var audioPlayer: AVAudioPlayer?
    private var synthesisTask: Task<Void, Never>?
    private var prefetchedAudio: (index: Int, task: Task<Data, Error>)?
    private var speechMetadata = OllamaSpeechMetadata.fallback
    private var shouldUseNeuralVoice = true

    init(
        voiceProfile: PetVoiceProfile = .defaultProfile,
        neuralClient: NeuralSpeechClient = NeuralSpeechClient()
    ) {
        self.voiceProfile = voiceProfile
        self.neuralClient = neuralClient
        super.init()
        synthesizer.delegate = self
    }

    func speak(
        _ text: String,
        speech: OllamaSpeechMetadata = .fallback,
        completion: @escaping () -> Void
    ) {
        stop()

        segments = PetSpeechSegmenter.segments(from: text, targetLength: 14, maximumLength: 18)
        Self.logger.info("Speak requested; chars=\(text.count) segments=\(self.segments.count)")
        guard !segments.isEmpty else {
            completion()
            return
        }

        self.completion = completion
        speechMetadata = speech
        currentSegmentIndex = 0
        isSpeaking = true
        shouldUseNeuralVoice = true
        speakCurrentSegment()
    }

    func stop() {
        synthesisTask?.cancel()
        synthesisTask = nil
        prefetchedAudio?.task.cancel()
        prefetchedAudio = nil
        audioPlayer?.stop()
        audioPlayer = nil
        activeUtterance = nil
        completion = nil
        isSpeaking = false
        isUsingNeuralVoice = false
        segments = []
        currentSegmentIndex = 0

        if synthesizer.isSpeaking || synthesizer.isPaused {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didStart utterance: AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, utteranceID == activeUtteranceID else {
                return
            }
            isSpeaking = true
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            self?.finish(utteranceID)
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        let utteranceID = ObjectIdentifier(utterance)
        Task { @MainActor [weak self] in
            guard let self, utteranceID == activeUtteranceID else {
                return
            }
            resetPlaybackState()
        }
    }

    private func speakCurrentSegment() {
        guard segments.indices.contains(currentSegmentIndex) else {
            finishAllSegments()
            return
        }

        let segment = segments[currentSegmentIndex]
        guard shouldUseNeuralVoice else {
            Self.logger.info("Using system voice for segment \(self.currentSegmentIndex + 1)/\(self.segments.count); chars=\(segment.count)")
            speakWithSystemVoice(segment)
            return
        }

        synthesisTask = Task { [weak self] in
            guard let self else {
                return
            }

            do {
                let startedAt = Date()
                let audioData: Data
                if let prefetchedAudio, prefetchedAudio.index == currentSegmentIndex {
                    self.prefetchedAudio = nil
                    audioData = try await prefetchedAudio.task.value
                } else {
                    audioData = try await neuralClient.audio(
                        for: segment,
                        profile: voiceProfile,
                        speech: speechMetadata
                    )
                }
                try Task.checkCancellation()
                Self.logger.info(
                    "Neural voice segment ready in \(Date().timeIntervalSince(startedAt), format: .fixed(precision: 2))s; segment=\(self.currentSegmentIndex + 1)/\(self.segments.count) chars=\(segment.count)"
                )
                let player = try AVAudioPlayer(data: audioData)
                player.delegate = self
                audioPlayer = player
                isUsingNeuralVoice = true
                player.prepareToPlay()
                guard player.play() else {
                    throw NeuralSpeechError.invalidResponse
                }
                prefetchNextSegment()
            } catch is CancellationError {
                return
            } catch {
                Self.logger.notice(
                    "Neural voice unavailable; falling back to system voice. segment=\(self.currentSegmentIndex + 1)/\(self.segments.count) error=\(error.localizedDescription, privacy: .public)"
                )
                prefetchedAudio?.task.cancel()
                prefetchedAudio = nil
                shouldUseNeuralVoice = false
                isUsingNeuralVoice = false
                speakWithSystemVoice(segment)
            }
        }
    }

    private func speakWithSystemVoice(_ segment: String) {
        let utterance = AVSpeechUtterance(string: segment)
        utterance.voice = AVSpeechSynthesisVoice(language: voiceLanguage(for: segment))
        utterance.rate = systemRate
        utterance.pitchMultiplier = systemPitch
        utterance.volume = 0.92

        activeUtterance = utterance
        synthesizer.speak(utterance)
    }

    private var activeUtteranceID: ObjectIdentifier? {
        activeUtterance.map(ObjectIdentifier.init)
    }

    private func finish(_ utteranceID: ObjectIdentifier) {
        guard utteranceID == activeUtteranceID else {
            return
        }

        activeUtterance = nil
        advanceToNextSegment()
    }

    private func advanceToNextSegment() {
        let nextIndex = currentSegmentIndex + 1
        guard segments.indices.contains(nextIndex) else {
            finishAllSegments()
            return
        }

        currentSegmentIndex = nextIndex
        speakCurrentSegment()
    }

    private func finishAllSegments() {
        synthesisTask = nil
        prefetchedAudio?.task.cancel()
        prefetchedAudio = nil
        audioPlayer = nil
        activeUtterance = nil
        isSpeaking = false
        isUsingNeuralVoice = false
        let completion = completion
        self.completion = nil
        completion?()
    }

    private func resetPlaybackState() {
        synthesisTask?.cancel()
        synthesisTask = nil
        prefetchedAudio?.task.cancel()
        prefetchedAudio = nil
        audioPlayer?.stop()
        audioPlayer = nil
        activeUtterance = nil
        completion = nil
        isSpeaking = false
        isUsingNeuralVoice = false
        segments = []
        currentSegmentIndex = 0
    }

    private var systemRate: Float {
        let baseRate = 0.47 * speechMetadata.speakingRate * voiceProfile.speakingRateMultiplier
        return Float(min(max(baseRate, 0.35), 0.62))
    }

    private func prefetchNextSegment() {
        let nextIndex = currentSegmentIndex + 1
        guard shouldUseNeuralVoice, segments.indices.contains(nextIndex) else {
            prefetchedAudio = nil
            return
        }

        let nextSegment = segments[nextIndex]
        let client = neuralClient
        let profile = voiceProfile
        let speech = speechMetadata
        prefetchedAudio = (
            nextIndex,
            Task {
                try await client.audio(
                    for: nextSegment,
                    profile: profile,
                    speech: speech
                )
            }
        )
    }

    private var systemPitch: Float {
        let offset: Double
        switch speechMetadata.emotion {
        case .happy, .surprised:
            offset = 0.08 * speechMetadata.intensity
        case .sad, .thoughtful:
            offset = -0.05 * speechMetadata.intensity
        case .angry:
            offset = -0.02
        case .embarrassed:
            offset = 0.04
        case .neutral:
            offset = 0
        }
        return Float(min(max(1.03 + offset, 0.85), 1.25))
    }

    private func voiceLanguage(for text: String) -> String {
        let containsJapanese = text.unicodeScalars.contains { scalar in
            (0x3040...0x30FF).contains(scalar.value)
                || (0x4E00...0x9FFF).contains(scalar.value)
        }
        return containsJapanese ? "ja-JP" : "en-US"
    }
}

extension PetSpeechOutput: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor [weak self] in
            guard let self, player === audioPlayer else {
                return
            }
            audioPlayer = nil
            advanceToNextSegment()
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor [weak self] in
            guard let self, player === audioPlayer else {
                return
            }
            audioPlayer = nil
            shouldUseNeuralVoice = false
            guard segments.indices.contains(currentSegmentIndex) else {
                finishAllSegments()
                return
            }
            speakWithSystemVoice(segments[currentSegmentIndex])
        }
    }
}
