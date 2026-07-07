import CoreGraphics
import Foundation

/// Anything that can turn a single image into a ready-to-animate avatar.
/// `AutoRigPipeline` is the built-in implementation; a future ML-based rigger
/// (or a hand-authoring tool) replaces it behind this protocol.
public protocol RiggingPipeline: Sendable {
    func makeAvatar(from image: CGImage) async throws -> RiggedAvatar
}

public enum RiggingError: Error, Equatable {
    case imageUnreadable
    case faceNotFound
    case textureEncodingFailed
}

/// The default automatic rigging pipeline. Every stage is injected, so any
/// single algorithm — segmentation, face estimation, the whole binding rules —
/// can be swapped without touching the others:
///
///     image → subject mask → face layout → part plan → layers → rig
public struct AutoRigPipeline: RiggingPipeline {
    public struct Options: Sendable {
        /// Longest side of the analysis bitmap heuristics run on.
        public var analysisMaxDimension: Int

        public init(analysisMaxDimension: Int = 256) {
            self.analysisMaxDimension = analysisMaxDimension
        }
    }

    public var options: Options
    /// Tried in order; the first non-nil mask wins.
    public var maskProviders: [any SubjectMaskProviding]
    public var faceEstimator: any FaceLayoutEstimating

    /// Default configuration: alpha channel first (character PNGs), Vision
    /// segmentation for opaque images, full frame as the safety net; anime
    /// heuristics lead face estimation with Vision as the photo fallback.
    public init(
        options: Options = Options(),
        maskProviders: [any SubjectMaskProviding] = [
            AlphaSubjectMaskProvider(),
            VisionSubjectMaskProvider(),
            FullFrameSubjectMaskProvider(),
        ],
        faceEstimator: any FaceLayoutEstimating = CompositeFaceEstimator(estimators: [
            AnimeFaceEstimator(),
            VisionFaceEstimator(),
        ])
    ) {
        self.options = options
        self.maskProviders = maskProviders
        self.faceEstimator = faceEstimator
    }

    public func makeAvatar(from image: CGImage) async throws -> RiggedAvatar {
        guard let source = Bitmap(image: image) else {
            throw RiggingError.imageUnreadable
        }
        let analysis = source.downscaled(maxDimension: options.analysisMaxDimension)
        let context = AnalysisContext(originalImage: image, analysis: analysis)

        var subjectMask: FloatPlane?
        var maskIsAuthoritative = true
        for provider in maskProviders {
            if let mask = await provider.mask(for: context) {
                subjectMask = mask
                maskIsAuthoritative = provider.isAuthoritativeAlpha
                break
            }
        }
        guard let mask = subjectMask else { throw RiggingError.faceNotFound }

        guard let layout = await faceEstimator.estimateLayout(context: context, subjectMask: mask) else {
            throw RiggingError.faceNotFound
        }

        let plan = PartPlanner.plan(
            layout: layout,
            subjectMask: mask,
            imageWidth: source.width,
            imageHeight: source.height
        )
        let layers = LayerFactory.extract(
            source: source,
            subjectMask: mask,
            plan: plan,
            sharpenMaskEdges: !maskIsAuthoritative
        )
        let rig = BindingSynthesizer.makeRig(plan: plan)

        var textures: [String: CGImage] = [:]
        let layerByPartID: [(String, Bitmap)] = [
            ("body", layers.body),
            ("head", layers.head),
            ("eyeLeft", layers.eyeLeft),
            ("eyeRight", layers.eyeRight),
            ("mouth", layers.mouth),
        ]
        for (partID, bitmap) in layerByPartID {
            guard let cgImage = bitmap.cgImage() else {
                throw RiggingError.textureEncodingFailed
            }
            textures[partID] = cgImage
        }
        return RiggedAvatar(rig: rig, textures: textures)
    }
}
