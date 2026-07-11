import Foundation

/// Maps automatic-turn progress to the profile-image blend. The frontal v2
/// rig owns the small-angle range; the side reference fades in only after the
/// real 3D yaw is already readable.
public enum QualityHybridTurnModel {
    public static func profileBlend(
        viewTurn: Float,
        sideDirection: QualitySideDirection,
        threeDLimit: Float = 0.35,
        fullProfileAt: Float = 0.85
    ) -> Float {
        let direction: Float = sideDirection == .right ? 1 : -1
        let supported = max(0, viewTurn * direction)
        guard fullProfileAt > threeDLimit else { return supported >= fullProfileAt ? 1 : 0 }
        let t = min(max((supported - threeDLimit) / (fullProfileAt - threeDLimit), 0), 1)
        return t * t * (3 - 2 * t)
    }
}
