import AppKit
import SwiftUI

struct RiggedCharacterRenderer: View {
    let image: NSImage
    let document: RigDocument
    let parameters: MotionParameters
    private let layers: [RiggedLayer]

    init(image: NSImage, document: RigDocument, parameters: MotionParameters) {
        self.image = image
        self.document = document
        self.parameters = parameters
        self.layers = RiggedLayerCache.layers(for: image, document: document)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                ForEach(layers) { layer in
                    let part = layer.part
                    Image(nsImage: layer.image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: partRect(part, in: proxy.size).width, height: partRect(part, in: proxy.size).height)
                        .clipShape(part.shape == .ellipse ? AnyShape(Ellipse()) : AnyShape(Rectangle()))
                        .scaleEffect(scale(for: part), anchor: UnitPoint(x: part.anchorPoint.x, y: part.anchorPoint.y))
                        .rotationEffect(.degrees(rotation(for: part)), anchor: UnitPoint(x: part.anchorPoint.x, y: part.anchorPoint.y))
                        .position(position(for: part, in: proxy.size))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .aspectRatio(document.imageSize.width / max(document.imageSize.height, 1), contentMode: .fit)
        .accessibilityLabel("Rigged character animated by Awkward Engine")
    }

    private func partRect(_ part: RigPart, in size: CGSize) -> CGRect {
        CGRect(
            x: part.normalizedRect.minX * size.width,
            y: part.normalizedRect.minY * size.height,
            width: part.normalizedRect.width * size.width,
            height: part.normalizedRect.height * size.height
        )
    }

    private func position(for part: RigPart, in size: CGSize) -> CGPoint {
        let rect = partRect(part, in: size)
        let offset = offset(for: part)
        return CGPoint(x: rect.midX + offset.width, y: rect.midY + offset.height)
    }

    private func offset(for part: RigPart) -> CGSize {
        switch part.kind {
        case .head, .hair:
            CGSize(width: 0, height: parameters.bodyLift + parameters.headBob)
        case .leftEye, .rightEye:
            CGSize(width: parameters.gazeX * 0.7, height: parameters.bodyLift + parameters.headBob + parameters.gazeY * 0.45)
        case .mouth:
            CGSize(width: 0, height: parameters.bodyLift + parameters.headBob)
        case .body:
            CGSize(width: 0, height: parameters.bodyLift * 0.38 + parameters.headBob * 0.12)
        }
    }

    private func rotation(for part: RigPart) -> Double {
        switch part.kind {
        case .head, .hair, .leftEye, .rightEye, .mouth:
            parameters.headTilt
        case .body:
            parameters.headTilt * 0.16
        }
    }

    private func scale(for part: RigPart) -> CGSize {
        switch part.kind {
        case .mouth:
            CGSize(width: 1 + parameters.mouthOpen * 0.10, height: 1 + parameters.mouthOpen * 0.95)
        case .leftEye, .rightEye:
            CGSize(width: parameters.eyeScale, height: max(0.08, parameters.eyeOpen))
        default:
            CGSize(width: 1, height: 1)
        }
    }
}

private struct RiggedLayer: Identifiable {
    var id: String
    var part: RigPart
    var image: NSImage
}

private enum RiggedLayerCache {
    private struct CacheKey: Hashable {
        let imageID: ObjectIdentifier
        let document: RigDocument
    }

    private struct CacheEntry {
        let sourceImage: NSImage
        let layers: [RiggedLayer]
    }

    private static let maximumEntryCount = 8
    private static var cachedEntries: [CacheKey: CacheEntry] = [:]
    private static var usageOrder: [CacheKey] = []

    static func layers(for image: NSImage, document: RigDocument) -> [RiggedLayer] {
        let key = CacheKey(imageID: ObjectIdentifier(image), document: document)
        if let entry = cachedEntries[key] {
            markAsRecentlyUsed(key)
            return entry.layers
        }

        let layers = extractLayers(from: image, document: document)
        cachedEntries[key] = CacheEntry(sourceImage: image, layers: layers)
        markAsRecentlyUsed(key)
        evictOldEntriesIfNeeded()
        return layers
    }

    private static func extractLayers(from image: NSImage, document: RigDocument) -> [RiggedLayer] {
        document.parts
            .sorted(by: { $0.zIndex < $1.zIndex })
            .compactMap { part -> RiggedLayer? in
                guard let layerImage = LayerExtractor.layerImage(from: image, part: part, document: document) else {
                    return nil
                }

                return RiggedLayer(id: part.id.uuidString, part: part, image: layerImage)
            }
    }

    private static func markAsRecentlyUsed(_ key: CacheKey) {
        usageOrder.removeAll(where: { $0 == key })
        usageOrder.append(key)
    }

    private static func evictOldEntriesIfNeeded() {
        while usageOrder.count > maximumEntryCount {
            let oldestKey = usageOrder.removeFirst()
            cachedEntries.removeValue(forKey: oldestKey)
        }
    }
}
