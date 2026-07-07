import Foundation

struct MotionParameters {
    var state: MotionState
    var bodyLift: Double
    var headTilt: Double
    var headBob: Double
    var eyeOpen: Double
    var eyeScale: Double
    var gazeX: Double
    var gazeY: Double
    var mouthOpen: Double
    var mouthSlant: Double
    var browLift: Double
    var cheekWarmth: Double
    /// True only when the caller has confirmed the character is actually producing speech (from
    /// `MotionContext.isSpeaking`, folded in by `CherryConnection`'s context-aware entry point).
    /// This is deliberately *not* derived from `mouthOpen`'s magnitude: ambient mouth chatter
    /// (thinking/listening resting energy) can exceed the same thresholds a real talk animation
    /// would use, so renderers must not infer "is speaking" from mouthOpen alone (see
    /// `OfficialSpriteTimeline.clip(for:parameters:)`). Defaults to `false` for every call site
    /// that does not know about speech (previews, context-free overloads).
    var isSpeaking: Bool = false

    static let neutral = MotionParameters(
        state: .idle,
        bodyLift: 0,
        headTilt: 0,
        headBob: 0,
        eyeOpen: 1,
        eyeScale: 1,
        gazeX: 0,
        gazeY: 0,
        mouthOpen: 0.08,
        mouthSlant: 0,
        browLift: 0,
        cheekWarmth: 0.25,
        isSpeaking: false
    )
}
