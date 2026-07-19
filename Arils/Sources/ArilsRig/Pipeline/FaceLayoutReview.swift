import CoreGraphics
import Foundation

/// Reasons an automatically estimated face layout deserves a human check.
/// These are deliberately data-only so the host app can localize the message.
public enum FaceLayoutReviewIssue: String, Sendable, Equatable, CaseIterable {
    case lowEstimatorConfidence
    case headExtendsTooLow
    case headIsTooLarge
    case eyesOutsideHead
    case eyesMisaligned
    case eyesTooCloseOrFar
    case mouthOutsideHead
    case mouthNotBelowEyes
    case mouthFarFromFaceAxis
}

/// Geometry validation performed before an estimated layout is turned into a
/// destructive layer cut. `confidence` combines the estimator's own score with
/// independent anatomical checks; it is advisory, not a claim of probability.
public struct FaceLayoutReview: Sendable, Equatable {
    public var confidence: Float
    public var issues: [FaceLayoutReviewIssue]

    public init(confidence: Float, issues: [FaceLayoutReviewIssue]) {
        self.confidence = min(max(confidence, 0), 1)
        self.issues = issues
    }

    public var requiresReview: Bool {
        confidence < 0.45 || !issues.isEmpty
    }
}

/// An estimated layout together with validation evidence for confirmation UI.
public struct FaceLayoutProposal: Sendable, Equatable {
    public var layout: FaceLayout
    public var review: FaceLayoutReview

    public init(layout: FaceLayout, review: FaceLayoutReview) {
        self.layout = layout
        self.review = review
    }
}

public enum FaceLayoutReviewer {
    /// Reviews original-image pixel coordinates against the selected subject.
    public static func review(
        layout: FaceLayout,
        subjectMask: FloatPlane,
        imageWidth: Int,
        imageHeight: Int
    ) -> FaceLayoutReview {
        let imageRect = CGRect(x: 0, y: 0, width: imageWidth, height: imageHeight)
        let subjectRect = subjectBounds(
            subjectMask,
            imageWidth: imageWidth,
            imageHeight: imageHeight
        ) ?? imageRect
        var issues: [FaceLayoutReviewIssue] = []

        if layout.confidence < 0.35 {
            issues.append(.lowEstimatorConfidence)
        }

        let head = layout.headRect
        let headH = max(1, head.height)
        let headW = max(1, head.width)
        let subjectH = max(1, subjectRect.height)
        let subjectW = max(1, subjectRect.width)

        if head.maxY > subjectRect.minY + subjectH * 0.48 {
            issues.append(.headExtendsTooLow)
        }
        if head.height > subjectH * 0.52 || head.width > subjectW * 0.92 {
            issues.append(.headIsTooLarge)
        }

        let leftEye = layout.eyeLeftRect
        let rightEye = layout.eyeRightRect
        let featureBounds = head.insetBy(dx: -headW * 0.02, dy: -headH * 0.02)
        if !featureBounds.contains(CGPoint(x: leftEye.midX, y: leftEye.midY))
            || !featureBounds.contains(CGPoint(x: rightEye.midX, y: rightEye.midY)) {
            issues.append(.eyesOutsideHead)
        }
        if abs(leftEye.midY - rightEye.midY) > headH * 0.14 {
            issues.append(.eyesMisaligned)
        }
        let eyeSeparation = rightEye.midX - leftEye.midX
        if eyeSeparation < headW * 0.12 || eyeSeparation > headW * 0.65 {
            issues.append(.eyesTooCloseOrFar)
        }

        let mouth = layout.mouthRect
        if !featureBounds.contains(CGPoint(x: mouth.midX, y: mouth.midY)) {
            issues.append(.mouthOutsideHead)
        }
        let eyesMidY = (leftEye.midY + rightEye.midY) / 2
        if mouth.midY <= eyesMidY + headH * 0.04 {
            issues.append(.mouthNotBelowEyes)
        }
        let faceAxisX = (leftEye.midX + rightEye.midX) / 2
        if abs(mouth.midX - faceAxisX) > max(headW * 0.15, abs(eyeSeparation) * 0.55) {
            issues.append(.mouthFarFromFaceAxis)
        }

        // Geometry penalties are intentionally stronger than the estimator's
        // self-confidence. A confident but anatomically impossible layout must
        // still surface as uncertain instead of silently cutting wrong layers.
        let geometryMultiplier = pow(0.78, Float(issues.filter { $0 != .lowEstimatorConfidence }.count))
        let confidence = min(max(layout.confidence * geometryMultiplier, 0), 1)
        return FaceLayoutReview(confidence: confidence, issues: issues)
    }

    private static func subjectBounds(
        _ mask: FloatPlane,
        imageWidth: Int,
        imageHeight: Int
    ) -> CGRect? {
        var minX = mask.width
        var minY = mask.height
        var maxX = -1
        var maxY = -1
        for y in 0..<mask.height {
            for x in 0..<mask.width where mask[x, y] > 0.5 {
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        let scaleX = CGFloat(imageWidth) / CGFloat(max(1, mask.width))
        let scaleY = CGFloat(imageHeight) / CGFloat(max(1, mask.height))
        return CGRect(
            x: CGFloat(minX) * scaleX,
            y: CGFloat(minY) * scaleY,
            width: CGFloat(maxX - minX + 1) * scaleX,
            height: CGFloat(maxY - minY + 1) * scaleY
        )
    }
}
