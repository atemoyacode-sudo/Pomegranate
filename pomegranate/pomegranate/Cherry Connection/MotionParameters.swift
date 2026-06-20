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
        cheekWarmth: 0.25
    )
}
