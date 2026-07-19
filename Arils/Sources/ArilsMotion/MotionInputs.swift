import Foundation
import simd

/// One frame of mouth state derived from audio (see `LipSyncAnalyzer`).
public struct LipSyncFrame: Sendable, Equatable {
    /// Mouth openness 0...1.
    public var open: Float
    /// Vowel-ish shape: -1 round/dark ("お・う"), +1 wide/bright ("い・え").
    public var form: Float

    public init(open: Float, form: Float) {
        self.open = open
        self.form = form
    }
}

/// A stroke over the character's head this frame.
public struct PettingInput: Sendable, Equatable {
    /// Stroke position normalized to the head area: x, y in -1...1
    /// (x positive = viewer's right, y positive = up).
    public var position: SIMD2<Float>
    /// Stroke velocity in the same normalized units per second.
    public var velocity: SIMD2<Float>

    public init(position: SIMD2<Float>, velocity: SIMD2<Float>) {
        self.position = position
        self.velocity = velocity
    }
}

/// Everything the outside world tells the motion system, sampled per frame.
///
/// The engine never reaches out to AppKit, audio, or the host app — hosts fill
/// this struct and the motion system stays a pure, testable state machine.
public struct MotionInputs: Sendable, Equatable {
    /// Gaze target normalized around the character: x, y in -1...1
    /// (x positive = viewer's right, y positive = up). nil = nothing to watch.
    public var pointer: SIMD2<Float>?
    /// True while the character is producing speech. Used as a fallback mouth
    /// driver when no `lipSync` frame is available.
    public var isSpeaking: Bool
    /// Audio-derived mouth state; overrides the procedural fallback.
    public var lipSync: LipSyncFrame?
    /// Active head-pat stroke, if any.
    public var petting: PettingInput?
    /// Arousal 0...1; scales idle-motion amplitude and breathing rate.
    public var energy: Float
    /// Optional host-driven head pitch in degrees. When present, it replaces
    /// only the gaze layer's head-pitch contribution; idle drift and transient
    /// motions such as a sneeze remain additive.
    public var headPitch: Float?

    public init(
        pointer: SIMD2<Float>? = nil,
        isSpeaking: Bool = false,
        lipSync: LipSyncFrame? = nil,
        petting: PettingInput? = nil,
        energy: Float = 0.5,
        headPitch: Float? = nil
    ) {
        self.pointer = pointer
        self.isSpeaking = isSpeaking
        self.lipSync = lipSync
        self.petting = petting
        self.energy = energy
        self.headPitch = headPitch
    }
}
