import CoreGraphics
import CoreVideo
import Foundation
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
