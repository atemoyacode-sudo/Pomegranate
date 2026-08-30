import Foundation

import ArilsCore

/// Orchestrates all motion layers into one parameter frame per update call.
///
/// Fixed layer order (breathing → idle sway → blink → gaze → lip sync → face
/// tracking bias → petting → hair physics). All state lives in the layers; the controller just
/// wires shared signals — e.g. it differentiates the resolved head angle to
/// drive the sway physics, and forwards petting impulses into the hair.
///
/// Deterministic: a given `seed` plus a given sequence of `(time, inputs)`
/// always produces the same output, which is what the regression tests rely on.
/// Not thread-safe; call from a single isolation domain (typically MainActor).
public final class MotionController {
    public struct Configuration: Sendable {
        public var seed: UInt64
        public var swayChannels: [SwayChannelSettings]
        /// Mean seconds between spontaneous sneezes; `.infinity` disables them
        /// (the manual `requestSneeze()` trigger keeps working either way).
        public var sneezeInterval: Double

        public init(
            seed: UInt64 = 0x0A71_15EE_D5EE_D001,
            swayChannels: [SwayChannelSettings] = SwayChannelSettings.standard,
            sneezeInterval: Double = 240
        ) {
            self.seed = seed
            self.swayChannels = swayChannels
            self.sneezeInterval = sneezeInterval
        }
    }

    private let breathing: BreathingLayer
    private let idleSway: IdleSwayLayer
    private let blink: BlinkLayer
    private let gaze: GazeLayer
    private let lipSync: LipSyncLayer
    private let faceTracking: FaceTrackingLayer
    private let petting: PettingLayer
    private let sneeze: SneezeLayer
    private let sway: SwaySimulator
    private var layers: [any MotionLayer]

    private var values: ParameterValues
    private var lastTime: Double?
    private var lastHeadAngle: Float?

    /// Frame deltas are clamped here so a background pause can't catapult
    /// springs and schedulers when updates resume.
    private static let maxDeltaTime: Float = 1.0 / 15.0

    public init(descriptors: [ParameterDescriptor], configuration: Configuration = Configuration()) {
        let seed = configuration.seed
        self.breathing = BreathingLayer(seed: seed)
        self.idleSway = IdleSwayLayer(seed: seed)
        self.blink = BlinkLayer(seed: seed)
        self.gaze = GazeLayer(seed: seed)
        self.lipSync = LipSyncLayer(seed: seed)
        self.faceTracking = FaceTrackingLayer()
        self.petting = PettingLayer()
        self.sneeze = SneezeLayer(seed: seed, averageInterval: configuration.sneezeInterval)
        self.sway = SwaySimulator(channels: configuration.swayChannels, seed: seed)
        self.layers = [breathing, idleSway, blink, gaze, lipSync, faceTracking, petting, sneeze]
        self.values = ParameterValues(descriptors: descriptors)
    }

    /// Forces a sneeze to start on the next update.
    public func requestSneeze() {
        sneeze.requestSneeze()
    }

    /// Computes the parameter frame for `time`. Call once per rendered frame
    /// with monotonically nondecreasing times.
    public func update(at time: Double, inputs: MotionInputs = MotionInputs()) -> [ParameterID: Float] {
        let rawDelta = Float(time - (lastTime ?? time))
        let deltaTime = Interpolation.clamp(rawDelta, 0...Self.maxDeltaTime)
        lastTime = time

        let context = MotionContext(time: time, deltaTime: deltaTime, inputs: inputs)
        values.clear()
        for layer in layers {
            layer.update(context: context, values: &values)
        }
        if let headPitch = context.inputs.headPitch, headPitch.isFinite {
            values.add(.angleY, headPitch)
        }

        // Hair physics is driven by how fast the head is actually moving
        // (post-blend), differentiated across frames.
        let interim = values.resolved()
        let headAngle = (interim[.angleZ] ?? 0) + 0.5 * (interim[.angleX] ?? 0)
        let headVelocity: Float
        if deltaTime > 0, let last = lastHeadAngle {
            headVelocity = (headAngle - last) / deltaTime
        } else {
            headVelocity = 0
        }
        lastHeadAngle = headAngle

        sway.update(
            context: context,
            headAngularVelocity: headVelocity,
            impulse: petting.consumeHairImpulse() + sneeze.consumeHairImpulse(),
            values: &values
        )
        return values.resolved()
    }
}
