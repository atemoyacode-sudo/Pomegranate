import AVFoundation
import Foundation
import Observation
import os

enum PetSpeechSegmenter {
    /// The segment tuning used for spoken replies. Shared by the full-reply path
    /// (`PetSpeechOutput.speak`) and the streamed-sentence path
    /// (`PetSpeechOutput.appendStreamedSentence`) so both produce identical granularity for the
    /// TTS requests and the response reader.
    static func spokenReplySegments(from text: String, isFirstSpokenText: Bool) -> [String] {
        segments(
            from: text,
            targetLength: 14,
            maximumLength: 18,
            shrinkFirstSegment: isFirstSpokenText
        )
    }

    static func segments(
        from text: String,
        targetLength: Int? = nil,
        maximumLength: Int = 80,
        shrinkFirstSegment: Bool = false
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

        let result = sentences.flatMap {
            splitLongSegment($0, targetLength: targetLength, maximumLength: maximumLength)
        }

        guard shrinkFirstSegment, let firstSegment = result.first else {
            return result
        }

        let shrunkFirst = shrinkLeadingSegment(firstSegment)
        guard shrunkFirst.count > 1 else {
            return result
        }
        return shrunkFirst + result.dropFirst()
    }

    /// Splits the first segment at its earliest natural pause (comma, reading-point, or similar)
    /// so the very first thing spoken is as short as possible, reducing time-to-first-audio. Only
    /// applied to the first segment; every later segment keeps its normal length. Falls back to
    /// returning the segment unchanged if it has no early break point worth using.
    private static func shrinkLeadingSegment(_ segment: String) -> [String] {
        let earlyBreaks: Set<Character> = [",", "，", "、", ";", "；", ":", "："]
        let characters = Array(segment)
        // Don't bother shrinking segments that are already short.
        guard characters.count > 10 else {
            return [segment]
        }

        // Search up to roughly the first half of the segment (or 24 characters, whichever is
        // smaller) for the earliest natural pause; going further defeats the purpose of shrinking.
        let searchLimit = min(characters.count - 2, max(6, min(24, characters.count / 2)))
        guard searchLimit >= 2 else {
            return [segment]
        }

        for index in 0...searchLimit where earlyBreaks.contains(characters[index]) {
            let breakIndex = index + 1
            let head = String(characters[..<breakIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            let tail = String(characters[breakIndex...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !head.isEmpty, !tail.isEmpty else {
                continue
            }
            return [head, tail]
        }

        return [segment]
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

    /// True while a `beginStreaming(...)` turn is still receiving sentences (LLM generation not
    /// finished yet). While true, running out of buffered segments waits for more instead of
    /// treating the reply as complete.
    private var isStreamingReply = false
    private var isStreamFinished = true
    private var streamWaitTask: Task<Void, Never>?

    /// Fired exactly once per `speak(...)`/`beginStreaming(...)` turn, right before the first
    /// segment's audio actually starts playing (neural WAV playback or system-voice utterance
    /// start). Used by `PetVoiceConversation` to record the `playbackStarted` TTFA mark without
    /// this file needing to know anything about `VoiceLatencyTracker`.
    var onPlaybackStarted: (() -> Void)?
    private var hasReportedPlaybackStarted = false

    /// Fired exactly once per turn, right after the first segment's neural TTS audio bytes are
    /// received from the local server (before playback actually starts). For system-voice
    /// fallback there is no separate network round trip, so this fires immediately before
    /// playback starts. Used for the `ttsResponseReceived` TTFA mark.
    var onFirstAudioReceived: (() -> Void)?
    private var hasReportedFirstAudioReceived = false

    init(
        voiceProfile: PetVoiceProfile = .defaultProfile,
        neuralClient: NeuralSpeechClient = NeuralSpeechClient()
    ) {
        self.voiceProfile = voiceProfile
        self.neuralClient = neuralClient
        super.init()
        synthesizer.delegate = self
    }

    /// Fire-and-forget preload of the neural voice model, meant to be called as soon as a voice
    /// conversation starts listening so the model is already warm by the time a reply is ready.
    /// Never throws and never touches `AVSpeechSynthesizer` state; if the local TTS server isn't
    /// running, this simply has no effect and the normal fallback path in `speakCurrentSegment()`
    /// still applies once a reply actually needs to be spoken.
    func warmUpNeuralVoice() {
        neuralClient.warmUp()
    }

    func speak(
        _ text: String,
        speech: OllamaSpeechMetadata = .fallback,
        completion: @escaping () -> Void
    ) {
        stop()

        segments = PetSpeechSegmenter.spokenReplySegments(from: text, isFirstSpokenText: true)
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
        isStreamingReply = false
        isStreamFinished = true
        hasReportedPlaybackStarted = false
        hasReportedFirstAudioReceived = false
        speakCurrentSegment()
    }

    /// Starts a pipelined turn: playback begins as soon as `appendStreamedSentence(...)` supplies
    /// the first sentence, instead of waiting for the whole reply. Callers must eventually call
    /// `finishStreaming()` (success) so buffering knows no more sentences are coming; on failure,
    /// callers should call `stop()` instead. If the LLM stream fails before any sentence arrives,
    /// nothing has started speaking yet, so the existing `speak(...)` fallback can run normally.
    func beginStreaming(
        speech: OllamaSpeechMetadata = .fallback,
        completion: @escaping () -> Void
    ) {
        stop()
        self.completion = completion
        speechMetadata = speech
        currentSegmentIndex = 0
        segments = []
        isStreamingReply = true
        isStreamFinished = false
        shouldUseNeuralVoice = true
        hasReportedPlaybackStarted = false
        hasReportedFirstAudioReceived = false
    }

    /// Appends a sentence produced mid-stream. The sentence is re-split with the same tuning as
    /// `speak(...)` (short natural phrases; the very first spoken text additionally shrunk to its
    /// earliest pause) so TTS request sizes and reader granularity match the full-reply path. If
    /// nothing is currently speaking, playback starts immediately; otherwise the new segments are
    /// queued and picked up once earlier ones finish. No-op if `beginStreaming(...)` was not
    /// called or the stream was already stopped/finished.
    func appendStreamedSentence(_ sentence: String) {
        guard isStreamingReply else {
            return
        }

        let wasEmpty = segments.isEmpty
        let newSegments = PetSpeechSegmenter.spokenReplySegments(
            from: sentence,
            isFirstSpokenText: wasEmpty
        )
        guard !newSegments.isEmpty else {
            return
        }

        let wasWaitingForThisSegment = streamWaitTask != nil && segments.count == currentSegmentIndex
        segments.append(contentsOf: newSegments)
        Self.logger.info(
            "Streamed sentence appended; chars=\(sentence.count) newSegments=\(newSegments.count) totalSegments=\(self.segments.count)"
        )

        if wasEmpty || wasWaitingForThisSegment {
            streamWaitTask?.cancel()
            streamWaitTask = nil
            isSpeaking = true
            speakCurrentSegment()
        }
    }

    /// Marks the streamed reply as complete. If segments are still queued or playing, playback
    /// continues normally and finishes once the last one is done; if nothing was ever appended
    /// (e.g. the model produced no usable sentence), the completion handler fires immediately.
    func finishStreaming() {
        guard isStreamingReply else {
            return
        }
        isStreamFinished = true
        isStreamingReply = false

        if segments.isEmpty {
            streamWaitTask?.cancel()
            streamWaitTask = nil
            finishAllSegments()
        } else if !isSpeaking, !segments.indices.contains(currentSegmentIndex) {
            streamWaitTask?.cancel()
            streamWaitTask = nil
            finishAllSegments()
        }
    }

    func stop() {
        streamWaitTask?.cancel()
        streamWaitTask = nil
        isStreamingReply = false
        isStreamFinished = true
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

    static func isCancellationError(_ error: Error) -> Bool {
        if error is CancellationError {
            return true
        }
        let cocoaError = error as NSError
        return cocoaError.domain == NSURLErrorDomain
            && cocoaError.code == NSURLErrorCancelled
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
            reportPlaybackStartedIfNeeded()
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
                reportFirstAudioReceivedIfNeeded()
                let player = try AVAudioPlayer(data: audioData)
                player.delegate = self
                audioPlayer = player
                isUsingNeuralVoice = true
                player.prepareToPlay()
                guard player.play() else {
                    throw NeuralSpeechError.invalidResponse
                }
                reportPlaybackStartedIfNeeded()
                prefetchNextSegment()
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, !Self.isCancellationError(error) else {
                    return
                }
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
        reportFirstAudioReceivedIfNeeded()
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
        if segments.indices.contains(nextIndex) {
            currentSegmentIndex = nextIndex
            speakCurrentSegment()
            return
        }

        guard isStreamingReply, !isStreamFinished else {
            finishAllSegments()
            return
        }

        // The stream is still generating and hasn't produced the next sentence yet: wait briefly
        // rather than declaring the reply finished. `appendStreamedSentence` cancels this task
        // and resumes playback once a new sentence arrives; `finishStreaming` lets it expire.
        currentSegmentIndex = nextIndex
        isSpeaking = false
        streamWaitTask?.cancel()
        streamWaitTask = Task { [weak self] in
            guard let self else {
                return
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(80))
                if Task.isCancelled {
                    return
                }
                if segments.indices.contains(nextIndex) {
                    isSpeaking = true
                    speakCurrentSegment()
                    return
                }
                if isStreamFinished {
                    finishAllSegments()
                    return
                }
            }
        }
    }

    private func reportPlaybackStartedIfNeeded() {
        guard !hasReportedPlaybackStarted else {
            return
        }
        hasReportedPlaybackStarted = true
        onPlaybackStarted?()
    }

    private func reportFirstAudioReceivedIfNeeded() {
        guard !hasReportedFirstAudioReceived else {
            return
        }
        hasReportedFirstAudioReceived = true
        onFirstAudioReceived?()
    }

    private func finishAllSegments() {
        synthesisTask = nil
        prefetchedAudio?.task.cancel()
        prefetchedAudio = nil
        audioPlayer = nil
        activeUtterance = nil
        isSpeaking = false
        isUsingNeuralVoice = false
        isStreamingReply = false
        isStreamFinished = true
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
        isStreamingReply = false
        isStreamFinished = true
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
