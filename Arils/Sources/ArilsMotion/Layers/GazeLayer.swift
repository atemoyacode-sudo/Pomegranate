import Foundation
import simd

import ArilsCore

/// Human-like pointer following. Deliberately imperfect:
/// - **interest** builds while the pointer moves and decays while it sits
///   still, so the character stops staring at a parked cursor;
/// - the eyes follow through a fast spring (a beat of lag), with an extra
///   velocity kick on large errors that reads as a saccade;
/// - the head follows the eyes at ~half gain through a much slower spring;
/// - during attention the character occasionally **averts** its gaze for a
///   moment before drifting back;
/// - with no pointer (or no interest) the eyes wander between idle fixation
///   points near the rest pose.
public final class GazeLayer: MotionLayer {
    private var rng: SeededRandom

    private var eyeSpring = SpringDamper2(value: .zero, frequency: 3.0, dampingRatio: 1.0)
    private var headSpring = SpringDamper2(value: .zero, frequency: 0.7, dampingRatio: 1.05)

    private var interest: Float = 0
    private var lastPointer: SIMD2<Float>?
    private var pointerStillSince: Double?

    private var aversionUntil: Double = 0
    private var aversionOffset = SIMD2<Float>.zero
    private var nextAversionCheck: Double = 0

    private var idleFixation = SIMD2<Float>.zero
    private var idleFixationUntil: Double = -.greatestFiniteMagnitude
    private var lastSaccadeTarget = SIMD2<Float>.zero

    public init(seed: UInt64) {
        self.rng = SeededRandom(seed: seed, stream: "gaze")
    }

    public func update(context: MotionContext, values: inout ParameterValues) {
        let time = context.time
        let dt = context.deltaTime

        // --- Interest bookkeeping ---------------------------------------
        if let pointer = context.inputs.pointer {
            if lastPointer == nil {
                // A pointer *appearing* is an attention event by itself, even
                // if it never moves again afterwards.
                interest = max(interest, 0.7)
            }
            let movement = simd_distance(pointer, lastPointer ?? pointer)
            if movement > 0.015 {
                pointerStillSince = nil
                interest = min(1, interest + movement * 2 + 0.2)
            } else {
                if pointerStillSince == nil { pointerStillSince = time }
                // A parked cursor gets boring after a few seconds.
                let stillFor = time - (pointerStillSince ?? time)
                interest -= dt * (stillFor > 4 ? 0.18 : 0.03)
            }
            lastPointer = pointer
        } else {
            interest -= dt * 0.8
            lastPointer = nil
        }
        interest = Interpolation.clamp(interest, 0...1)

        let attending = context.inputs.pointer != nil && interest > 0.12

        // --- Target selection --------------------------------------------
        var target: SIMD2<Float>
        if attending, let pointer = context.inputs.pointer {
            if time < aversionUntil {
                // Looking away: mostly the aversion offset, a hint of the target.
                target = simd_clamp(pointer * 0.15 + aversionOffset, SIMD2(-1, -1), SIMD2(1, 1))
            } else {
                if time >= nextAversionCheck {
                    nextAversionCheck = time + Double(rng.float(in: 2.6...6.5))
                    if rng.chance(0.4) {
                        aversionUntil = time + Double(rng.float(in: 0.6...1.6))
                        aversionOffset = SIMD2(
                            rng.float(in: 0.35...0.75) * (rng.chance(0.5) ? 1 : -1),
                            rng.float(in: -0.1...0.45)
                        )
                    }
                }
                // Slight undershoot; eyes rarely pin a target dead center.
                target = simd_clamp(pointer, SIMD2(-1, -1), SIMD2(1, 1)) * 0.88
            }
        } else {
            if time >= idleFixationUntil {
                idleFixation = SIMD2(rng.float(in: -0.35...0.35), rng.float(in: -0.15...0.25))
                idleFixationUntil = time + Double(rng.float(in: 1.2...3.4))
            }
            target = idleFixation
        }

        // --- Eyes: spring + saccade kick on large errors -------------------
        let error = simd_distance(target, eyeSpring.value)
        let targetShift = simd_distance(target, lastSaccadeTarget)
        if error > 0.28, targetShift > 0.12 {
            // A saccade is one response to a meaningful target change, not a
            // per-frame force. Reapplying this kick every display refresh made
            // high-refresh displays accelerate the eyes much more strongly.
            eyeSpring.velocity += (target - eyeSpring.value) * 16
            lastSaccadeTarget = target
        }
        let eyes = eyeSpring.step(toward: target, deltaTime: dt)

        // --- Head follows at partial gain, much more slowly ----------------
        let head = headSpring.step(toward: target * 0.55, deltaTime: dt)

        values.override(.eyeBallX, eyes.x)
        values.override(.eyeBallY, eyes.y)
        values.add(.angleX, head.x * 14)
        // A host-driven Quality pitch replaces this one gaze contribution,
        // not the complete angleY channel: idle drift and sneeze motion are
        // composed later by MotionController and must remain visible.
        if context.inputs.headPitch == nil {
            values.add(.angleY, head.y * 9)
        }
        // A touch of roll makes horizontal head turns look curious, not robotic.
        values.add(.angleZ, head.x * 2.2)
    }
}
