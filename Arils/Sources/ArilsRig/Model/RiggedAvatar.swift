import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A rig paired with the extracted per-part textures — the ready-to-render unit.
///
/// `@unchecked Sendable`: `CGImage` is immutable after creation, so sharing
/// across isolation domains is safe even though it doesn't declare Sendable.
public struct RiggedAvatar: @unchecked Sendable {
    public var rig: AvatarRig
    /// Part ID → texture (the pixels for that part's `rect`, straight or
    /// premultiplied alpha as produced by the pipeline).
    public var textures: [String: CGImage]

    public init(rig: AvatarRig, textures: [String: CGImage]) {
        self.rig = rig
        self.textures = textures
    }
}

/// Persistent form of a `RiggedAvatar`: rig JSON-compatible document plus
/// PNG-encoded textures, packed into one binary property list.
///
/// Rigging runs once per image; hosts should archive the result and reload it
/// on subsequent launches instead of re-running the pipeline.
public struct AvatarArchive: Codable, Sendable {
    public var rig: AvatarRig
    public var texturePNGs: [String: Data]

    public init(rig: AvatarRig, texturePNGs: [String: Data]) {
        self.rig = rig
        self.texturePNGs = texturePNGs
    }

    public enum ArchiveError: Error {
        case textureEncodingFailed(partID: String)
        case textureDecodingFailed(partID: String)
    }

    public init(avatar: RiggedAvatar) throws {
        var pngs: [String: Data] = [:]
        for (partID, image) in avatar.textures {
            guard let data = Self.pngData(from: image) else {
                throw ArchiveError.textureEncodingFailed(partID: partID)
            }
            pngs[partID] = data
        }
        self.init(rig: avatar.rig, texturePNGs: pngs)
    }

    public func makeAvatar() throws -> RiggedAvatar {
        var textures: [String: CGImage] = [:]
        for (partID, data) in texturePNGs {
            guard let image = Self.image(fromPNG: data) else {
                throw ArchiveError.textureDecodingFailed(partID: partID)
            }
            textures[partID] = image
        }
        var repairedRig = rig
        // A briefly used automatic-rig revision duplicated a rectangular
        // `neckForeground` strip above the moving head. It could contain hair
        // and shoulder pixels and expose hard bands during a turn. Strip that
        // obsolete generated part while loading so locally saved previews from
        // that revision recover without requiring the source image again.
        if repairedRig.parts.contains(where: { $0.id == "neckForeground" }) {
            repairedRig.parts.removeAll { $0.id == "neckForeground" }
            textures.removeValue(forKey: "neckForeground")
        }
        return RiggedAvatar(rig: repairedRig, textures: textures)
    }

    /// Serializes to a single binary blob suitable for writing to disk.
    public func data() throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(self)
    }

    public init(data: Data) throws {
        self = try PropertyListDecoder().decode(AvatarArchive.self, from: data)
    }

    // MARK: - PNG helpers

    static func pngData(from image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data as CFMutableData,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    static func image(fromPNG data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}
