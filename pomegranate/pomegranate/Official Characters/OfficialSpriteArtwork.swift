import AppKit

enum OfficialSpriteArtwork {
    private static let cache = NSCache<NSString, NSImage>()

    static func image(character: OfficialCharacter, clip: OfficialSpriteClip, frameIndex: Int) -> NSImage? {
        guard let assetName = OfficialSpriteTimeline.assetName(
            characterAssetName: character.assetName,
            clip: clip,
            frameIndex: frameIndex
        ) else {
            return nil
        }

        if let cached = cache.object(forKey: assetName as NSString) {
            return cached
        }

        guard let image = NSImage(named: assetName) else {
            return nil
        }

        cache.setObject(image, forKey: assetName as NSString)
        return image
    }
}
