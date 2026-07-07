import CoreGraphics
import Foundation

enum OfficialSpriteClip: String, CaseIterable, Codable, Identifiable {
    case idle
    case blink
    case talk
    case thinking
    case surprised
    case happy

    var id: String { rawValue }

    var framesPerSecond: Double {
        switch self {
        case .idle:
            4
        case .blink:
            9
        case .talk:
            6
        case .thinking:
            3
        case .surprised:
            4
        case .happy:
            5
        }
    }

    var frames: [OfficialSpriteFrame] {
        switch self {
        case .idle:
            [
                OfficialSpriteFrame(y: 0.0, scaleY: 1.000, rotation: 0.0),
                OfficialSpriteFrame(y: -0.8, scaleY: 1.002, rotation: -0.25),
                OfficialSpriteFrame(y: -1.3, scaleY: 1.004, rotation: -0.10),
                OfficialSpriteFrame(y: -0.7, scaleY: 1.002, rotation: 0.18),
                OfficialSpriteFrame(y: 0.1, scaleY: 1.000, rotation: 0.25),
                OfficialSpriteFrame(y: 0.5, scaleY: 0.998, rotation: 0.10),
                OfficialSpriteFrame(y: 0.2, scaleY: 0.999, rotation: -0.12),
                OfficialSpriteFrame(y: 0.0, scaleY: 1.000, rotation: 0.0)
            ]
        case .blink:
            [
                OfficialSpriteFrame(y: 0.0, blink: 0.0),
                OfficialSpriteFrame(y: -0.3, blink: 0.34),
                OfficialSpriteFrame(y: -0.2, blink: 0.72),
                OfficialSpriteFrame(y: 0.0, blink: 1.0),
                OfficialSpriteFrame(y: -0.1, blink: 0.52),
                OfficialSpriteFrame(y: 0.0, blink: 0.0)
            ]
        case .talk:
            [
                OfficialSpriteFrame(y: 0.0, mouth: 0.16),
                OfficialSpriteFrame(y: -0.8, scaleY: 1.003, mouth: 0.48, rotation: -0.14),
                OfficialSpriteFrame(y: -0.3, mouth: 0.28),
                OfficialSpriteFrame(y: -1.0, scaleY: 1.004, mouth: 0.72, rotation: 0.16),
                OfficialSpriteFrame(y: -0.5, mouth: 0.34),
                OfficialSpriteFrame(y: 0.0, mouth: 0.08)
            ]
        case .thinking:
            [
                OfficialSpriteFrame(y: 0.2, mouth: 0.02, rotation: -1.0, gaze: CGPoint(x: -0.8, y: 0.4)),
                OfficialSpriteFrame(y: -0.2, mouth: 0.02, rotation: -1.8, gaze: CGPoint(x: -1.1, y: 0.3)),
                OfficialSpriteFrame(y: 0.0, mouth: 0.02, rotation: -1.5, gaze: CGPoint(x: -0.9, y: 0.2)),
                OfficialSpriteFrame(y: 0.3, mouth: 0.02, rotation: -0.8, gaze: CGPoint(x: -0.6, y: 0.4))
            ]
        case .surprised:
            [
                OfficialSpriteFrame(y: -3.0, scaleX: 1.014, scaleY: 1.020, mouth: 0.85, rotation: 0.0),
                OfficialSpriteFrame(y: -1.2, scaleX: 1.006, scaleY: 1.008, mouth: 0.56, rotation: 0.0),
                OfficialSpriteFrame(y: -2.2, scaleX: 1.010, scaleY: 1.014, mouth: 0.68, rotation: 0.0),
                OfficialSpriteFrame(y: -0.8, scaleX: 1.003, scaleY: 1.004, mouth: 0.42, rotation: 0.0)
            ]
        case .happy:
            [
                OfficialSpriteFrame(y: -1.5, scaleX: 1.006, scaleY: 1.006, mouth: 0.28, rotation: 0.6, sparkle: 0.5),
                OfficialSpriteFrame(y: -3.2, scaleX: 1.012, scaleY: 1.012, mouth: 0.44, rotation: -0.5, sparkle: 0.9),
                OfficialSpriteFrame(y: -1.0, scaleX: 1.004, scaleY: 1.004, mouth: 0.32, rotation: 0.4, sparkle: 0.55),
                OfficialSpriteFrame(y: -2.4, scaleX: 1.010, scaleY: 1.010, mouth: 0.50, rotation: -0.2, sparkle: 0.8)
            ]
        }
    }
}

struct OfficialSpriteFrame: Equatable {
    var y: Double = 0
    var scaleX: Double = 1
    var scaleY: Double = 1
    var mouth: Double = 0
    var blink: Double = 0
    var rotation: Double = 0
    var gaze: CGPoint = .zero
    var sparkle: Double = 0

    func interpolated(to next: OfficialSpriteFrame, progress: Double) -> OfficialSpriteFrame {
        let eased = max(0, min(1, progress))
        return OfficialSpriteFrame(
            y: lerp(y, next.y, eased),
            scaleX: lerp(scaleX, next.scaleX, eased),
            scaleY: lerp(scaleY, next.scaleY, eased),
            mouth: lerp(mouth, next.mouth, eased),
            blink: lerp(blink, next.blink, eased),
            rotation: lerp(rotation, next.rotation, eased),
            gaze: CGPoint(
                x: lerp(gaze.x, next.gaze.x, eased),
                y: lerp(gaze.y, next.gaze.y, eased)
            ),
            sparkle: lerp(sparkle, next.sparkle, eased)
        )
    }

    private func lerp(_ start: Double, _ end: Double, _ progress: Double) -> Double {
        start + (end - start) * progress
    }
}

enum OfficialSpriteTimeline {
    /// Picks which baked animation clip should play. This must key off `parameters.isSpeaking` —
    /// a caller-confirmed "the character is actually producing speech right now" flag — rather
    /// than `mouthOpen`'s magnitude. `CherryConnection.mouthOpen(time:energy:state:)` produces
    /// ambient mouth chatter even while thinking/listening (resting speech energy of 0.34/0.72
    /// respectively) that can exceed thresholds a real talk animation would use, which used to
    /// make the `talk` clip fire while merely thinking or listening. The `talk` clip's frames
    /// carry their own `y`/`rotation` offsets distinct from `idle`/`thinking`, so a spurious clip
    /// switch was visible as the whole face (and therefore the mouth/eye overlays drawn against
    /// it) jumping out of alignment whenever a state tag changed — the "ずれ" bug report.
    static func clip(for expression: OfficialCharacterExpression, parameters: MotionParameters) -> OfficialSpriteClip {
        if parameters.state == .surprised || expression == .surprised {
            return .surprised
        }

        if parameters.isSpeaking {
            return .talk
        }

        switch expression {
        case .happy:
            return .happy
        case .thinking:
            return .thinking
        case .awkward:
            return .thinking
        case .surprised:
            return .surprised
        case .neutral:
            break
        }

        if parameters.state == .thinking {
            return .thinking
        }

        return .idle
    }

    static func frame(for clip: OfficialSpriteClip, at time: TimeInterval) -> OfficialSpriteFrame {
        let frames = clip.frames
        guard !frames.isEmpty else {
            return OfficialSpriteFrame()
        }

        return frames[frameIndex(for: clip, at: time)]
    }

    static func frameIndex(for clip: OfficialSpriteClip, at time: TimeInterval) -> Int {
        let frames = clip.frames
        guard !frames.isEmpty else {
            return 0
        }

        return Int(floor(time * clip.framesPerSecond)) % frames.count
    }

    static func nextFrameIndex(for clip: OfficialSpriteClip, at time: TimeInterval) -> Int {
        let frames = clip.frames
        guard !frames.isEmpty else {
            return 0
        }

        return (frameIndex(for: clip, at: time) + 1) % frames.count
    }

    static func frameProgress(for clip: OfficialSpriteClip, at time: TimeInterval) -> Double {
        let raw = time * clip.framesPerSecond
        let progress = raw - floor(raw)
        return progress * progress * (3 - 2 * progress)
    }

    /// Blinking has a single source of truth now: `CherryConnection` computes the blink curve
    /// once (deterministically, from time/awkwardness/transition state) and folds it into
    /// `parameters.eyeOpen`. This function only translates that already-blinked `eyeOpen` value
    /// into how far the sprite's blink clip should close — it no longer runs its own independent
    /// periodic cycle, which used to fight with Cherry Connection's blink and any other
    /// renderer-local blink cadence.
    static func blinkAmount(at time: TimeInterval, parameters: MotionParameters) -> Double {
        _ = time
        return max(0, min(1, (0.22 - parameters.eyeOpen) / 0.22))
    }

    static func assetName(characterAssetName: String?, clip: OfficialSpriteClip, frameIndex: Int) -> String? {
        guard let characterAssetName else {
            return nil
        }

        return "\(characterAssetName)_\(clip.rawValue)_\(frameIndex)"
    }
}
