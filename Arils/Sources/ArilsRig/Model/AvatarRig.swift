import CoreGraphics
import Foundation

import ArilsCore

/// Configuration for one physics-driven sway output (hair, ribbons, ...).
///
/// The rig only *describes* the oscillator; the motion module integrates it.
/// Keeping the description here means a saved rig fully determines how its
/// hair behaves, while the simulation code stays swappable.
public struct SwayChannel: Codable, Equatable, Sendable {
    /// Parameter the simulated sway is written to (e.g. `hairFrontSway`).
    public var output: ParameterID
    /// Natural frequency in Hz. Light fringes ~1.6, heavy back hair ~0.9.
    public var frequency: Float
    /// Damping ratio; < 1 keeps a little wobble after excitation.
    public var dampingRatio: Float
    /// How strongly head angular velocity excites this channel.
    public var headDrive: Float
    /// Constant low-level noise excitation so hair never freezes solid.
    public var breeze: Float

    public init(
        output: ParameterID,
        frequency: Float,
        dampingRatio: Float,
        headDrive: Float,
        breeze: Float
    ) {
        self.output = output
        self.frequency = frequency
        self.dampingRatio = dampingRatio
        self.headDrive = headDrive
        self.breeze = breeze
    }
}

public struct PhysicsRig: Codable, Equatable, Sendable {
    public var channels: [SwayChannel]

    public init(channels: [SwayChannel] = []) {
        self.channels = channels
    }
}

/// The complete, serializable rig document: everything needed to animate a
/// character except the pixel data itself (see `AvatarArchive` for that).
public struct AvatarRig: Codable, Equatable, Sendable {
    public static let currentFormatVersion = 2

    public var formatVersion: Int
    /// Source image dimensions in pixels; all part rects/meshes live in this space.
    public var imageWidth: Int
    public var imageHeight: Int
    public var parts: [AvatarPart]
    public var parameters: [ParameterDescriptor]
    public var physics: PhysicsRig

    public init(
        formatVersion: Int = AvatarRig.currentFormatVersion,
        imageWidth: Int,
        imageHeight: Int,
        parts: [AvatarPart],
        parameters: [ParameterDescriptor],
        physics: PhysicsRig = PhysicsRig()
    ) {
        self.formatVersion = formatVersion
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.parts = parts
        self.parameters = parameters
        self.physics = physics
    }

    public func part(withID id: String) -> AvatarPart? {
        parts.first { $0.id == id }
    }

    public func firstPart(ofKind kind: PartKind) -> AvatarPart? {
        parts.first { $0.kind == kind }
    }

    /// Parts in draw order (back to front).
    public var partsInDrawOrder: [AvatarPart] {
        parts.sorted { $0.zOrder < $1.zOrder }
    }
}
