import AppKit
import Foundation

struct SavedPetCharacter: Codable {
    var document: RigDocument?
    var imageData: Data?
    var officialCharacterID: String?
    var officialExpression: OfficialCharacterExpression?
    /// Serialized Arils `AvatarArchive` (rig + part textures). When present,
    /// the floating pet renders through the Arils engine instead of
    /// `RiggedCharacterRenderer`. Optional so older saved pets keep decoding.
    var arilsArchiveData: Data?
    /// Serialized Arils `QualityAvatarArchive` (front + side views). Preferred
    /// over `arilsArchiveData` when present. Optional for the same reason.
    var qualityArchiveData: Data?

    var image: NSImage? {
        guard let imageData else {
            return nil
        }
        return NSImage(data: imageData)
    }

    var officialCharacter: OfficialCharacter? {
        OfficialCharacterCatalog.exactCharacter(id: officialCharacterID)
    }
}

enum PetCharacterStore {
    private static let fileName = "PomegranatePet.json"

    static var fileURL: URL {
        let baseURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return baseURL
            .appendingPathComponent("Pomegranate", isDirectory: true)
            .appendingPathComponent(fileName)
    }

    static func save(
        image: NSImage,
        document: RigDocument,
        arilsArchiveData: Data? = nil,
        qualityArchiveData: Data? = nil
    ) throws {
        guard let imageData = image.tiffRepresentation else {
            throw CocoaError(.fileWriteUnknown)
        }

        let payload = SavedPetCharacter(
            document: document,
            imageData: imageData,
            officialCharacterID: nil,
            officialExpression: nil,
            arilsArchiveData: arilsArchiveData,
            qualityArchiveData: qualityArchiveData
        )
        try write(payload)
    }

    static func save(officialCharacterID: String, expression: OfficialCharacterExpression) throws {
        let payload = SavedPetCharacter(
            document: nil,
            imageData: nil,
            officialCharacterID: officialCharacterID,
            officialExpression: expression,
            arilsArchiveData: nil,
            qualityArchiveData: nil
        )
        try write(payload)
    }

    private static func write(_ payload: SavedPetCharacter) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        let data = try encoder.encode(payload)

        let directoryURL = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
    }

    static func load() -> SavedPetCharacter? {
        guard let data = try? Data(contentsOf: fileURL) else {
            return nil
        }

        return try? JSONDecoder().decode(SavedPetCharacter.self, from: data)
    }
}

enum PetDraftStore {
    private static let key = "Pomegranate.PetDraftText"

    static func load() -> String {
        UserDefaults.standard.string(forKey: key) ?? ""
    }

    static func save(_ text: String) {
        UserDefaults.standard.set(text, forKey: key)
    }
}
