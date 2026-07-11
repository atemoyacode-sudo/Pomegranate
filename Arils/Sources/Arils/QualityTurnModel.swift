import Foundation

import ArilsCore
import ArilsRig

/// Pure logic behind automatic view turning: maps the gaze target's horizontal
/// position to a `viewTurn` value.
///
/// - A **dead zone** keeps the character frontal while the target is near
///   center, so small gaze wander never flickers the profile in and out.
/// - Beyond it, the turn ramps smoothly and saturates before the target
///   reaches the edge, so "looking clearly to the side" reads as a full turn.
/// - The archive's declared side can reach the full profile. The unsupported
///   side is capped at the frontal depth rig's small-angle range and never
///   reveals or mirrors the profile image.
/// - A soft spring smooths the transitions; losing the target eases back to
///   frontal instead of snapping.
struct QualityTurnModel {
    /// |gazeX| toward the supported side below this stays frontal.
    var deadZone: Float = 0.3
    /// |gazeX| at which the turn saturates to the full profile.
    var fullTurnAt: Float = 0.75
    private var spring = SpringDamper(value: 0, frequency: 1.1, dampingRatio: 1.0)

    /// Current smoothed turn value (matches `QualityCharacterEngine.viewTurn`).
    var value: Float { spring.value }

    /// Advances the model. `gazeX` is the horizontal gaze target (-1...1,
    /// positive = viewer's right) or nil when nothing is being watched.
    @discardableResult
    mutating func step(
        gazeX: Float?,
        sideDirection: QualitySideDirection,
        deltaTime: Float
    ) -> Float {
        let direction: Float = sideDirection == .right ? 1 : -1
        let target: Float
        if let gazeX {
            // Positive when looking toward the side we actually have art for.
            let towardSupportedSide = gazeX * direction
            if towardSupportedSide >= 0 {
                let magnitude = Interpolation.smoothstep(deadZone, fullTurnAt, towardSupportedSide)
                target = magnitude * direction
            } else {
                // No profile art exists here, but the frontal depth rig can
                // safely cover the opposite small-angle range.
                let magnitude = Interpolation.smoothstep(deadZone, fullTurnAt, -towardSupportedSide)
                target = magnitude * -direction * 0.35
            }
        } else {
            target = 0
        }
        return spring.step(toward: target, deltaTime: deltaTime)
    }
}
