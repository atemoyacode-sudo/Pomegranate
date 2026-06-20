import Foundation

enum SpeechInputState: Equatable {
    case idle
    case requestingPermission
    case listening
    case transcribing
    case failed
}

enum SpeechInputAuthorization: Equatable {
    case notDetermined
    case granted
    case denied
}

enum SpeechRecognitionBackend: Equatable {
    case dictationTranscriber
    case legacySpeechRecognizer
}

struct SpeechTranscriptAccumulator {
    private(set) var bestText = ""

    mutating func reset() {
        bestText = ""
    }

    @discardableResult
    mutating func accept(_ candidate: String?) -> String {
        guard let candidate else {
            return bestText
        }

        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return bestText
        }

        bestText = trimmed
        return bestText
    }
}

struct ProgressiveSpeechTranscript {
    private(set) var finalizedText = ""
    private(set) var volatileText = ""

    var text: String {
        [finalizedText, volatileText]
            .filter { !$0.isEmpty }
            .joined(separator: finalizedText.isEmpty || volatileText.isEmpty ? "" : " ")
    }

    mutating func reset() {
        finalizedText = ""
        volatileText = ""
    }

    @discardableResult
    mutating func accept(_ candidate: String, isFinal: Bool) -> String {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return text
        }

        if isFinal {
            if finalizedText.isEmpty {
                finalizedText = trimmed
            } else {
                finalizedText += " " + trimmed
            }
            volatileText = ""
        } else {
            volatileText = trimmed
        }
        return text
    }
}

struct SpeechAudioMeter {
    static func level<S: Sequence>(from samples: S) -> Double where S.Element == Float {
        var sum = 0.0
        var count = 0

        for sample in samples {
            let value = Double(sample)
            sum += value * value
            count += 1
        }

        guard count > 0 else {
            return 0
        }

        return min(1, sqrt(sum / Double(count)) * 5)
    }
}

struct SpeechSilenceDetector {
    var minimumLevelThreshold = 0.008
    var requiredSilence = 1.15
    var calibrationDuration = 0.55

    private(set) var lastVoiceTime: TimeInterval?
    private(set) var hasObservedTranscript = false
    private(set) var calibratedThreshold = 0.008
    private var calibrationStartedAt: TimeInterval?
    private var calibrationTotal = 0.0
    private var calibrationSamples = 0

    init(
        minimumLevelThreshold: Double = 0.008,
        requiredSilence: Double = 1.15,
        calibrationDuration: Double = 0.55
    ) {
        self.minimumLevelThreshold = minimumLevelThreshold
        self.requiredSilence = requiredSilence
        self.calibrationDuration = calibrationDuration
        calibratedThreshold = minimumLevelThreshold
    }

    mutating func reset() {
        lastVoiceTime = nil
        hasObservedTranscript = false
        calibratedThreshold = minimumLevelThreshold
        calibrationStartedAt = nil
        calibrationTotal = 0
        calibrationSamples = 0
    }

    mutating func noteTranscriptActivity(at time: TimeInterval) {
        hasObservedTranscript = true
        lastVoiceTime = time
    }

    mutating func shouldFinalize(
        audioLevel: Double,
        hasTranscript: Bool,
        at time: TimeInterval
    ) -> Bool {
        updateCalibration(audioLevel: audioLevel, at: time)

        if audioLevel > calibratedThreshold {
            lastVoiceTime = time
        }

        if hasTranscript && !hasObservedTranscript {
            noteTranscriptActivity(at: time)
        }

        guard hasObservedTranscript, let lastVoiceTime else {
            return false
        }

        return time - lastVoiceTime >= requiredSilence
    }

    private mutating func updateCalibration(audioLevel: Double, at time: TimeInterval) {
        guard calibrationDuration > 0 else {
            return
        }
        if calibrationStartedAt == nil {
            calibrationStartedAt = time
        }
        guard let calibrationStartedAt,
              time - calibrationStartedAt <= calibrationDuration else {
            return
        }

        calibrationTotal += audioLevel
        calibrationSamples += 1
        let noiseFloor = calibrationTotal / Double(calibrationSamples)
        calibratedThreshold = max(minimumLevelThreshold, min(1, noiseFloor * 2.4))
    }
}
