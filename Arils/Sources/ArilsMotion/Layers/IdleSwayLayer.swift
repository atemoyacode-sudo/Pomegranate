import Foundation

import ArilsCore

/// Slow, never-repeating posture drift: head angles, torso lean, arm micro
/// motion. Multi-octave value noise supplies the "random but intentional"
/// wander; a soft spring on every channel adds inertia so changes of direction
/// ease in instead of pivoting instantly.
public final class IdleSwayLayer: MotionLayer {
    private struct Channel {
        let parameter: ParameterID
        let noise: ValueNoise1D
        let frequency: Float
        let amplitude: Float
        var spring: SpringDamper

        init(parameter: ParameterID, seed: UInt64, frequency: Float, amplitude: Float) {
            self.parameter = parameter
            self.noise = ValueNoise1D(seed: BitMix.mix(seed ^ BitMix.hash(parameter.rawValue)))
            self.frequency = frequency
            self.amplitude = amplitude
            self.spring = SpringDamper(value: 0, frequency: 0.5, dampingRatio: 1.0)
        }
    }

    private var channels: [Channel]
    private let shiftNoise: ValueNoise1D
    private let seed: UInt64

    /// Seconds between candidate "posture shift" windows — occasionally the
    /// character re-settles its weight more visibly than the ambient drift.
    private let shiftWindow: Double = 14

    public init(seed: UInt64) {
        self.seed = seed
        self.shiftNoise = ValueNoise1D(seed: BitMix.mix(seed ^ BitMix.hash("idle.shift")))
        self.channels = [
            Channel(parameter: .angleX, seed: seed, frequency: 0.13, amplitude: 4.5),
            Channel(parameter: .angleY, seed: seed, frequency: 0.11, amplitude: 2.5),
            Channel(parameter: .angleZ, seed: seed, frequency: 0.09, amplitude: 3.2),
            Channel(parameter: .bodyAngleX, seed: seed, frequency: 0.07, amplitude: 2.0),
            Channel(parameter: .bodyAngleZ, seed: seed, frequency: 0.06, amplitude: 1.4),
            Channel(parameter: .bodyY, seed: seed, frequency: 0.10, amplitude: 0.05),
            Channel(parameter: .armLeftSway, seed: seed, frequency: 0.08, amplitude: 0.45),
            Channel(parameter: .armRightSway, seed: seed, frequency: 0.085, amplitude: 0.45),
        ]
    }

    public func update(context: MotionContext, values: inout ParameterValues) {
        let t = Float(context.time)
        let energyScale = 0.6 + 0.8 * context.inputs.energy

        for index in channels.indices {
            let target = channels[index].noise.fbm(at: t * channels[index].frequency, octaves: 3)
                * channels[index].amplitude * energyScale
            let value = channels[index].spring.step(toward: target, deltaTime: context.deltaTime)
            values.add(channels[index].parameter, value)
        }

        // Posture shift: a deterministic hash decides, per 14 s window, whether
        // the character leans into a new resting pose during that window.
        let window = Int64((context.time / shiftWindow).rounded(.down))
        let hash = BitMix.mix(seed ^ UInt64(bitPattern: window) &* 0x517C_C1B7_2722_0A95)
        if BitMix.unitFloat(hash) < 0.55 {
            let offset = (BitMix.unitFloat(hash &+ 1) * 2 - 1) * 1.6
            let windowPhase = Float((context.time - Double(window) * shiftWindow) / shiftWindow)
            // Ease in over the first 20% of the window, ease out over the last 20%.
            let envelope = Interpolation.smoothstep(0, 0.2, windowPhase)
                * Interpolation.smoothstep(0, 0.2, 1 - windowPhase)
            values.add(.bodyAngleX, offset * envelope)
            values.add(.bodyY, -0.03 * envelope)
        }
    }
}
