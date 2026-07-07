import Foundation

import ArilsCore

/// Stochastic blink scheduler with a human blink profile: fast close, brief
/// hold, slower open, occasional double blinks. Owns the eye-openness base via
/// `override`; other layers (petting squint) may still `add` on top.
public final class BlinkLayer: MotionLayer {
    private var rng: SeededRandom
    private var nextBlinkAt: Double = .nan
    private var blinkStartedAt: Double = -.greatestFiniteMagnitude

    // Blink profile (seconds).
    private let closeDuration: Float = 0.07
    private let holdDuration: Float = 0.05
    private let openDuration: Float = 0.17

    public init(seed: UInt64) {
        self.rng = SeededRandom(seed: seed, stream: "blink")
    }

    public func update(context: MotionContext, values: inout ParameterValues) {
        if nextBlinkAt.isNaN {
            nextBlinkAt = context.time + Double(rng.float(in: 0.6...2.0))
        }
        if context.time >= nextBlinkAt {
            blinkStartedAt = context.time
            if rng.chance(0.18) {
                // Double blink: schedule the follow-up right after this one.
                nextBlinkAt = context.time + 0.34
            } else {
                nextBlinkAt = context.time + Double(rng.float(in: 2.0...5.4))
            }
        }

        let elapsed = Float(context.time - blinkStartedAt)
        let closed: Float
        if elapsed < closeDuration {
            closed = Interpolation.smoothstep(0, closeDuration, elapsed)
        } else if elapsed < closeDuration + holdDuration {
            closed = 1
        } else {
            let opening = elapsed - closeDuration - holdDuration
            closed = 1 - Interpolation.smoothstep(0, openDuration, opening)
        }

        let openness = 1 - closed
        values.override(.eyeLeftOpen, openness)
        values.override(.eyeRightOpen, openness)
    }
}
