import CoreGraphics
import CoreVideo
import Foundation
import simd
import Vision

/// Everything the analysis stages share: the original image, an analysis-sized
/// bitmap, and the scale factor between the two.
///
/// `@unchecked Sendable`: `CGImage` is immutable, so read-only sharing is safe.
public struct AnalysisContext: @unchecked Sendable {
    public let originalImage: CGImage
    /// Downscaled working copy (longest side ~256 px) — all heuristics run here.
    public let analysis: Bitmap
    /// Multiply analysis coordinates by this to get original-image pixels.
    public let scaleToOriginal: CGFloat

    public init(originalImage: CGImage, analysis: Bitmap) {
        self.originalImage = originalImage
        self.analysis = analysis
        self.scaleToOriginal = analysis.width > 0
            ? CGFloat(originalImage.width) / CGFloat(analysis.width)
            : 1
    }
}

/// Produces a soft subject mask (1 = character, 0 = background) at analysis
/// resolution. Implementations are tried in order until one succeeds, so the
/// segmentation algorithm is swappable without touching the pipeline.
public protocol SubjectMaskProviding: Sendable {
    func mask(for context: AnalysisContext) async -> FloatPlane?

    /// True when partial mask values are real coverage (an actual alpha
    /// channel). False for estimated masks (Vision segmentation), whose soft
    /// edges include background pixels — layer extraction then sharpens the
    /// edge so an opaque background doesn't fringe the character.
    var isAuthoritativeAlpha: Bool { get }
}

/// Uses the image's own alpha channel — the best possible mask when the user
/// drops in a transparent-background PNG (the common case for character art).
public struct AlphaSubjectMaskProvider: SubjectMaskProviding {
    /// Fraction of pixels that must be transparent for the alpha channel to be
    /// considered a real cutout rather than a fully opaque photo.
    private static let minimumTransparentFraction: Float = 0.02

    public let isAuthoritativeAlpha = true

    public init() {}

    public func mask(for context: AnalysisContext) async -> FloatPlane? {
        let plane = context.analysis.alphaPlane()
        var transparent = 0
        for value in plane.values where value < 0.1 {
            transparent += 1
        }
        let fraction = Float(transparent) / Float(max(1, plane.values.count))
        guard fraction >= Self.minimumTransparentFraction else { return nil }
        return plane
    }
}

/// Vision-based foreground segmentation for opaque images (photos, JPEG art).
public struct VisionSubjectMaskProvider: SubjectMaskProviding {
    public let isAuthoritativeAlpha = false

    public init() {}

    public func mask(for context: AnalysisContext) async -> FloatPlane? {
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: context.originalImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let observation = request.results?.first else { return nil }
        let pixelBuffer: CVPixelBuffer
        do {
            pixelBuffer = try observation.generateScaledMaskForImage(
                forInstances: observation.allInstances,
                from: handler
            )
        } catch {
            return nil
        }
        return Self.plane(from: pixelBuffer, targetWidth: context.analysis.width, targetHeight: context.analysis.height)
    }

    static func plane(from pixelBuffer: CVPixelBuffer, targetWidth: Int, targetHeight: Int) -> FloatPlane? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let sourceWidth = CVPixelBufferGetWidth(pixelBuffer)
        let sourceHeight = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let format = CVPixelBufferGetPixelFormatType(pixelBuffer)
        guard sourceWidth > 0, sourceHeight > 0, targetWidth > 0, targetHeight > 0 else { return nil }

        var plane = FloatPlane(width: targetWidth, height: targetHeight)
        for y in 0..<targetHeight {
            let sourceY = min(sourceHeight - 1, y * sourceHeight / targetHeight)
            for x in 0..<targetWidth {
                let sourceX = min(sourceWidth - 1, x * sourceWidth / targetWidth)
                let value: Float
                switch format {
                case kCVPixelFormatType_OneComponent32Float:
                    let row = base.advanced(by: sourceY * bytesPerRow)
                        .assumingMemoryBound(to: Float.self)
                    value = row[sourceX]
                default:
                    // Treat anything else as single-component 8-bit.
                    let row = base.advanced(by: sourceY * bytesPerRow)
                        .assumingMemoryBound(to: UInt8.self)
                    value = Float(row[sourceX]) / 255
                }
                plane[x, y] = min(max(value, 0), 1)
            }
        }
        return plane
    }
}

/// Separates a character from a mostly uniform opaque background by flooding
/// background-colored pixels inward from the image border. Unlike a simple
/// per-pixel color key, the flood fill preserves dark details enclosed by the
/// character silhouette (eyes, clothes, shadows) as foreground.
///
/// This is intentionally a fallback after Vision segmentation. It targets the
/// common illustration/export shape of an opaque PNG or JPEG with a flat
/// studio-color background; varied photographic backgrounds are rejected.
/// Note: an arbiter that computed both this and the Vision mask and picked by
/// coverage was tried and reverted — a flood that leaks through
/// background-colored hair can lose as little area as Vision's rounded blob,
/// so coverage cannot tell the two failure modes apart. See
/// `Arils/ROADMAP_POSE.md` (マスク品質) for the criteria a future retry needs.
public struct BorderBackgroundSubjectMaskProvider: SubjectMaskProviding {
    public let isAuthoritativeAlpha = false

    public init() {}

    public func mask(for context: AnalysisContext) async -> FloatPlane? {
        let bitmap = context.analysis
        guard bitmap.width >= 8, bitmap.height >= 8 else { return nil }

        var borderColors: [SIMD3<Float>] = []
        borderColors.reserveCapacity((bitmap.width + bitmap.height) * 2)

        func straightColor(x: Int, y: Int) -> SIMD3<Float>? {
            let pixel = bitmap.rgba(x: x, y: y)
            guard pixel.w > 0.98 else { return nil }
            return SIMD3(pixel.x, pixel.y, pixel.z) / pixel.w
        }

        for x in 0..<bitmap.width {
            if let color = straightColor(x: x, y: 0) { borderColors.append(color) }
            if let color = straightColor(x: x, y: bitmap.height - 1) { borderColors.append(color) }
        }
        if bitmap.height > 2 {
            for y in 1..<(bitmap.height - 1) {
                if let color = straightColor(x: 0, y: y) { borderColors.append(color) }
                if let color = straightColor(x: bitmap.width - 1, y: y) { borderColors.append(color) }
            }
        }
        guard borderColors.count >= 16 else { return nil }

        let mean = borderColors.reduce(SIMD3<Float>.zero, +) / Float(borderColors.count)
        let variance = borderColors.reduce(Float.zero) { partial, color in
            let delta = color - mean
            return partial + simd_dot(delta, delta)
        } / Float(borderColors.count)
        let deviation = sqrt(max(0, variance))

        // A highly varied border is not a flat-background illustration. Let
        // the pipeline report that it cannot isolate the subject instead of
        // manufacturing a full-frame silhouette.
        guard deviation <= 0.10 else { return nil }
        let threshold = min(0.18, max(0.055, 0.055 + deviation * 2.5))

        var isBackground = [Bool](repeating: false, count: bitmap.width * bitmap.height)
        var queue: [Int] = []
        queue.reserveCapacity(bitmap.width * bitmap.height / 2)

        func isBackgroundColor(x: Int, y: Int) -> Bool {
            guard let color = straightColor(x: x, y: y) else { return false }
            return simd_distance(color, mean) <= threshold
        }

        func enqueue(_ x: Int, _ y: Int) {
            guard x >= 0, x < bitmap.width, y >= 0, y < bitmap.height else { return }
            let index = y * bitmap.width + x
            guard !isBackground[index], isBackgroundColor(x: x, y: y) else { return }
            isBackground[index] = true
            queue.append(index)
        }

        for x in 0..<bitmap.width {
            enqueue(x, 0)
            enqueue(x, bitmap.height - 1)
        }
        for y in 0..<bitmap.height {
            enqueue(0, y)
            enqueue(bitmap.width - 1, y)
        }

        var cursor = 0
        while cursor < queue.count {
            let index = queue[cursor]
            cursor += 1
            let x = index % bitmap.width
            let y = index / bitmap.width
            enqueue(x - 1, y)
            enqueue(x + 1, y)
            enqueue(x, y - 1)
            enqueue(x, y + 1)
        }

        var result = FloatPlane(width: bitmap.width, height: bitmap.height)
        var foregroundCount = 0
        for index in result.values.indices where !isBackground[index] {
            result.values[index] = 1
            foregroundCount += 1
        }
        let coverage = Float(foregroundCount) / Float(max(1, result.values.count))
        guard coverage >= 0.02, coverage <= 0.90 else { return nil }
        return result
    }
}

/// Last-resort mask: the whole image is "subject". Keeps the pipeline total.
public struct FullFrameSubjectMaskProvider: SubjectMaskProviding {
    /// The constant all-ones mask has no partial edges; sharpening is a no-op,
    /// so it may as well be authoritative.
    public let isAuthoritativeAlpha = true

    public init() {}

    public func mask(for context: AnalysisContext) async -> FloatPlane? {
        FloatPlane(width: context.analysis.width, height: context.analysis.height, fill: 1)
    }
}
