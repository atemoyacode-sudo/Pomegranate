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
    case subjectNotFound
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
        /// Longest side used only for face features. Subject segmentation and
        /// connected-component work stay cheap at `analysisMaxDimension`.
        public var faceAnalysisMaxDimension: Int

        public init(analysisMaxDimension: Int = 256, faceAnalysisMaxDimension: Int = 768) {
            self.analysisMaxDimension = analysisMaxDimension
            self.faceAnalysisMaxDimension = max(analysisMaxDimension, faceAnalysisMaxDimension)
        }
    }

    public var options: Options
    /// Tried in order; the first non-nil mask wins.
    public var maskProviders: [any SubjectMaskProviding]
    public var faceEstimator: any FaceLayoutEstimating
    /// Optional archive-build-time repair. Failure is deliberately non-fatal:
    /// `LayerFactory` always has a deterministic low-frequency fallback.
    public var occlusionInpainter: (any OcclusionInpaintingProviding)?

    /// Default configuration: alpha channel first (character PNGs), Vision
    /// segmentation for opaque images, then a flat-background flood fill for
    /// illustration exports. A full-frame mask is deliberately not a default:
    /// it erases the silhouette information the head/neck estimator requires.
    /// Anime heuristics lead face estimation with Vision as the photo fallback.
    public init(
        options: Options = Options(),
        maskProviders: [any SubjectMaskProviding] = [
            AlphaSubjectMaskProvider(),
            VisionSubjectMaskProvider(),
            BorderBackgroundSubjectMaskProvider(),
        ],
        faceEstimator: any FaceLayoutEstimating = CompositeFaceEstimator(estimators: [
            AnimeFaceEstimator(),
            VisionFaceEstimator(),
        ]),
        occlusionInpainter: (any OcclusionInpaintingProviding)? = nil
    ) {
        self.options = options
        self.maskProviders = maskProviders
        self.faceEstimator = faceEstimator
        self.occlusionInpainter = occlusionInpainter
    }

    public func makeAvatar(from image: CGImage) async throws -> RiggedAvatar {
        let prepared = try await prepare(image: image)
        return try await makeAvatar(prepared: prepared, subjectMask: prepared.subjectMask)
    }

    /// Estimates and independently reviews the face layout before layer cuts
    /// are made. Hosts should use this for confirmation/manual-correction UI.
    public func faceLayoutProposal(
        from image: CGImage,
        selecting candidate: RiggingSubjectCandidate? = nil
    ) async throws -> FaceLayoutProposal {
        let prepared = try await prepare(image: image)
        let mask = try selectedMask(for: candidate, in: prepared)
        return try await faceLayoutProposal(prepared: prepared, subjectMask: mask)
    }

    /// Builds from a user-confirmed layout. The selected subject mask is still
    /// honored, so manual face correction does not reintroduce other figures.
    public func makeAvatar(
        from image: CGImage,
        selecting candidate: RiggingSubjectCandidate? = nil,
        faceLayout: FaceLayout
    ) async throws -> RiggedAvatar {
        let prepared = try await prepare(image: image)
        let mask = try selectedMask(for: candidate, in: prepared)
        return try await buildAvatar(
            prepared: prepared,
            subjectMask: mask,
            faceLayout: faceLayout
        ).avatar
    }

    /// Returns separately selectable foreground regions. Touching or overlapping
    /// figures intentionally remain one candidate; this API never guesses a
    /// separation that is not present in the mask.
    public func subjectCandidates(from image: CGImage) async throws -> [RiggingSubjectCandidate] {
        let prepared = try await prepare(image: image)
        return SubjectCandidates.candidates(in: prepared.subjectMask)
    }

    /// Auto-rigs just one previously discovered candidate, making every other
    /// disconnected foreground component transparent before layer extraction.
    public func makeAvatar(from image: CGImage, selecting candidate: RiggingSubjectCandidate) async throws -> RiggedAvatar {
        let prepared = try await prepare(image: image)
        guard let selectedMask = SubjectCandidates.mask(in: prepared.subjectMask, selecting: candidate.id) else {
            throw RiggingError.subjectNotFound
        }
        return try await makeAvatar(prepared: prepared, subjectMask: selectedMask)
    }

    /// Assesses whether two references are usable as a front/profile quality
    /// pair. The result is advisory and intentionally preserves uncertainty.
    public func assessQualityPair(
        front: CGImage,
        side: CGImage,
        sideFileName: String,
        frontCandidate: RiggingSubjectCandidate? = nil,
        sideCandidate: RiggingSubjectCandidate? = nil
    ) async throws -> QualityPairAssessment {
        let frontInput = try await prepare(image: front)
        let sideInput = try await prepare(image: side)
        let frontMask = try selectedMask(for: frontCandidate, in: frontInput)
        let sideMask = try selectedMask(for: sideCandidate, in: sideInput)
        return await QualityPairInspector.assess(
            front: (frontInput.context, frontMask),
            side: (sideInput.context, sideMask),
            faceEstimator: faceEstimator,
            sideFileName: sideFileName
        )
    }

    /// Builds and archives both independently rigged views after reporting
    /// confidence. The caller decides whether warnings require confirmation.
    public func makeQualityArchive(
        front: CGImage,
        side: CGImage,
        sideDirection: QualitySideDirection,
        sideFileName: String,
        frontCandidate: RiggingSubjectCandidate? = nil,
        sideCandidate: RiggingSubjectCandidate? = nil,
        frontFaceLayout: FaceLayout? = nil,
        sideFaceLayout: FaceLayout? = nil
    ) async throws -> QualityAvatarArchive {
        let frontInput = try await prepare(image: front)
        let sideInput = try await prepare(image: side)
        let frontMask = try selectedMask(for: frontCandidate, in: frontInput)
        let sideMask = try selectedMask(for: sideCandidate, in: sideInput)
        let assessment = await QualityPairInspector.assess(
            front: (frontInput.context, frontMask),
            side: (sideInput.context, sideMask),
            faceEstimator: faceEstimator,
            sideFileName: sideFileName
        )
        var frontBuild = try await buildAvatar(
            prepared: frontInput,
            subjectMask: frontMask,
            faceLayout: frontFaceLayout
        )
        let sideBuild = try await buildAvatar(
            prepared: sideInput,
            subjectMask: sideMask,
            faceLayout: sideFaceLayout
        )
        let sideAvatar = sideBuild.avatar
        let registration = QualityViewRegistration.automatic(front: frontBuild.avatar.rig, side: sideAvatar.rig)
        let thickness = ThicknessProfile.fromSideMask(sideMask).alignedToFront(
            rowCount: frontMask.height,
            frontImageHeight: frontInput.source.height,
            sideImageHeight: sideInput.source.height,
            registration: registration
        )
        let depth = SilhouetteDepthEstimator().estimate(frontMask: frontMask, sideThickness: thickness)
        frontBuild.avatar.rig = BindingSynthesizer.makeDepthRig(
            plan: frontBuild.plan,
            depthMap: depth,
            depthScalePixels: Float(sideInput.source.width) * registration.sideScale,
            maximumHeadDepthPixels: BindingSynthesizer.recommendedHeadDepthCap(plan: frontBuild.plan)
        )
        return try QualityAvatarArchive(
            front: AvatarArchive(avatar: frontBuild.avatar),
            side: AvatarArchive(avatar: sideAvatar),
            sideDirection: sideDirection,
            registration: registration,
            assessment: assessment
        )
    }

    private struct PreparedInput {
        var source: Bitmap
        var context: AnalysisContext
        var faceContext: AnalysisContext
        var subjectMask: FloatPlane
        var maskIsAuthoritative: Bool
    }

    private struct AvatarBuild {
        var avatar: RiggedAvatar
        var plan: PartPlan
    }

    private func prepare(image: CGImage) async throws -> PreparedInput {
        guard let source = Bitmap(image: image) else {
            throw RiggingError.imageUnreadable
        }
        let analysis = source.downscaled(maxDimension: options.analysisMaxDimension)
        let context = AnalysisContext(originalImage: image, analysis: analysis)
        let faceAnalysis = source.downscaled(maxDimension: options.faceAnalysisMaxDimension)
        let faceContext = AnalysisContext(originalImage: image, analysis: faceAnalysis)

        var subjectMask: FloatPlane?
        var maskIsAuthoritative = true
        for provider in maskProviders {
            if let mask = await provider.mask(for: context) {
                subjectMask = mask
                maskIsAuthoritative = provider.isAuthoritativeAlpha
                break
            }
        }
        guard let mask = subjectMask else { throw RiggingError.subjectNotFound }

        return PreparedInput(
            source: source,
            context: context,
            faceContext: faceContext,
            subjectMask: mask,
            maskIsAuthoritative: maskIsAuthoritative
        )
    }

    private func makeAvatar(prepared: PreparedInput, subjectMask: FloatPlane) async throws -> RiggedAvatar {
        try await buildAvatar(prepared: prepared, subjectMask: subjectMask).avatar
    }

    private func buildAvatar(
        prepared: PreparedInput,
        subjectMask: FloatPlane,
        faceLayout: FaceLayout? = nil
    ) async throws -> AvatarBuild {
        let layout: FaceLayout
        if let faceLayout {
            layout = faceLayout
        } else {
            layout = try await faceLayoutProposal(
                prepared: prepared,
                subjectMask: subjectMask
            ).layout
        }

        let plan = PartPlanner.plan(
            layout: layout,
            subjectMask: subjectMask,
            imageWidth: prepared.source.width,
            imageHeight: prepared.source.height
        )
        var inpaintedSource: Bitmap?
        if let occlusionInpainter,
           let request = LayerFactory.occlusionInpaintingRequest(
               source: prepared.source,
               subjectMask: subjectMask,
               plan: plan,
               sharpenMaskEdges: !prepared.maskIsAuthoritative
           ),
           let result = try? await occlusionInpainter.inpaint(request),
           result.width == prepared.source.width,
           result.height == prepared.source.height {
            inpaintedSource = Bitmap(image: result)
        }
        let layers = LayerFactory.extract(
            source: prepared.source,
            subjectMask: subjectMask,
            plan: plan,
            sharpenMaskEdges: !prepared.maskIsAuthoritative,
            inpaintedSource: inpaintedSource
        )
        let rig = BindingSynthesizer.makeRig(plan: plan)

        var textures: [String: CGImage] = [:]
        let layerByPartID: [(String, Bitmap)] = [
            ("body", layers.body),
            ("neckSeam", layers.neckSeam),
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
        return AvatarBuild(avatar: RiggedAvatar(rig: rig, textures: textures), plan: plan)
    }

    private func faceLayoutProposal(
        prepared: PreparedInput,
        subjectMask: FloatPlane
    ) async throws -> FaceLayoutProposal {
        let faceMask = resized(
            subjectMask,
            width: prepared.faceContext.analysis.width,
            height: prepared.faceContext.analysis.height
        )
        guard let layout = await faceEstimator.estimateLayout(
            context: prepared.faceContext,
            subjectMask: faceMask
        ) else {
            throw RiggingError.faceNotFound
        }
        let review = FaceLayoutReviewer.review(
            layout: layout,
            subjectMask: subjectMask,
            imageWidth: prepared.source.width,
            imageHeight: prepared.source.height
        )
        return FaceLayoutProposal(layout: layout, review: review)
    }

    private func resized(_ source: FloatPlane, width: Int, height: Int) -> FloatPlane {
        guard width > 0, height > 0 else { return FloatPlane(width: 0, height: 0) }
        guard source.width != width || source.height != height else { return source }
        var result = FloatPlane(width: width, height: height)
        for y in 0..<height {
            let v = height > 1 ? Float(y) / Float(height - 1) : 0
            for x in 0..<width {
                let u = width > 1 ? Float(x) / Float(width - 1) : 0
                result[x, y] = source.sample(u: u, v: v)
            }
        }
        return result
    }

    private func selectedMask(
        for candidate: RiggingSubjectCandidate?,
        in prepared: PreparedInput
    ) throws -> FloatPlane {
        guard let candidate else { return prepared.subjectMask }
        guard let selected = SubjectCandidates.mask(in: prepared.subjectMask, selecting: candidate.id) else {
            throw RiggingError.subjectNotFound
        }
        return selected
    }
}
