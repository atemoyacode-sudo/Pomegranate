import Foundation

import ArilsCore

/// Drives the mouth from audio when a `LipSyncFrame` is supplied, or from a
/// procedural syllable pattern while `isSpeaking` without audio. Openness runs
/// through an attack/release envelope (mouths snap open, drift shut); form
/// through a spring so vowel shapes morph instead of popping.
public final class LipSyncLayer: MotionLayer {
    private var openEnvelope = AttackReleaseEnvelope(value: 0, attack: 0.035, release: 0.11)
    private var formSpring = SpringDamper(value: 0, frequency: 4.0, dampingRatio: 1.0)
    private let syllableNoise: ValueNoise1D

    public init(seed: UInt64) {
        self.syllableNoise = ValueNoise1D(seed: BitMix.mix(seed ^ BitMix.hash("lipsync")))
    }

    public func update(context: MotionContext, values: inout ParameterValues) {
        let dt = context.deltaTime
        let targetOpen: Float
        let targetForm: Float

        if let frame = context.inputs.lipSync {
            targetOpen = Interpolation.clamp(frame.open, 0...1)
            targetForm = Interpolation.clamp(frame.form, -1...1)
        } else if context.inputs.isSpeaking {
            // Procedural fallback: noise bursts at syllable rate (~5-8 Hz)
            // gated so pauses between "words" appear naturally.
            let t = Float(context.time)
            let burst = syllableNoise.fbm(at: t * 6.2, octaves: 2)
            let gate = Interpolation.smoothstep(-0.15, 0.25, syllableNoise.value(at: t * 0.9 + 40))
            targetOpen = Interpolation.clamp((0.12 + 0.62 * abs(burst)) * gate, 0...1)
            targetForm = syllableNoise.value(at: t * 2.1 + 80) * 0.5
        } else {
            targetOpen = 0
            targetForm = 0
        }

        let open = openEnvelope.step(toward: targetOpen, deltaTime: dt)
        let form = formSpring.step(toward: targetForm, deltaTime: dt)

        values.override(.mouthOpen, open)
        values.override(.mouthForm, form)
    }
}
