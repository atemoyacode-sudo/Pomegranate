import CoreGraphics
import Foundation

/// Where the face lives in the source image, in original-image pixels.
///
/// `headRect` spans hair-top to neck; eye rects are the visible eye units
/// (lashes + iris for anime art), "left" always meaning the *viewer's* left.
public struct FaceLayout: Sendable, Equatable {
    public var headRect: CGRect
    public var eyeLeftRect: CGRect
    public var eyeRightRect: CGRect
    public var mouthRect: CGRect
    /// 0...1 — how much the estimator trusts this layout. Composite estimation
    /// uses it to arbitrate between algorithms.
    public var confidence: Float

    public init(
        headRect: CGRect,
        eyeLeftRect: CGRect,
        eyeRightRect: CGRect,
        mouthRect: CGRect,
        confidence: Float
    ) {
        self.headRect = headRect
        self.eyeLeftRect = eyeLeftRect
        self.eyeRightRect = eyeRightRect
        self.mouthRect = mouthRect
        self.confidence = confidence
    }

    public func scaled(by factor: CGFloat) -> FaceLayout {
        func scale(_ rect: CGRect) -> CGRect {
            CGRect(
                x: rect.minX * factor,
                y: rect.minY * factor,
                width: rect.width * factor,
                height: rect.height * factor
            )
        }
        return FaceLayout(
            headRect: scale(headRect),
            eyeLeftRect: scale(eyeLeftRect),
            eyeRightRect: scale(eyeRightRect),
            mouthRect: scale(mouthRect),
            confidence: confidence
        )
    }
}

/// One face-layout algorithm. The pipeline runs several and arbitrates, so new
/// detectors (an ML anime-face model, say) drop in without touching anything else.
public protocol FaceLayoutEstimating: Sendable {
    /// Layout in *original-image* pixels, or nil if this algorithm found nothing.
    func estimateLayout(context: AnalysisContext, subjectMask: FloatPlane) async -> FaceLayout?
}

/// Tries estimators in order and keeps the most confident result, preferring
/// earlier estimators on ties. A minimum-confidence floor keeps garbage out.
public struct CompositeFaceEstimator: FaceLayoutEstimating {
    public var estimators: [any FaceLayoutEstimating]
    public var minimumConfidence: Float

    public init(estimators: [any FaceLayoutEstimating], minimumConfidence: Float = 0.05) {
        self.estimators = estimators
        self.minimumConfidence = minimumConfidence
    }

    public func estimateLayout(context: AnalysisContext, subjectMask: FloatPlane) async -> FaceLayout? {
        var best: FaceLayout?
        for estimator in estimators {
            guard let layout = await estimator.estimateLayout(context: context, subjectMask: subjectMask) else {
                continue
            }
            guard layout.confidence >= minimumConfidence else { continue }
            if layout.confidence > (best?.confidence ?? -1) {
                best = layout
            }
        }
        return best
    }
}
