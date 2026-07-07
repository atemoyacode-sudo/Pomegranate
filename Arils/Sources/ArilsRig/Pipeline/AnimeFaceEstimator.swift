import CoreGraphics
import Foundation

import ArilsCore

/// Heuristic face-layout estimator tuned for anime/illustration characters,
/// where Apple Vision's photo-trained face detection usually fails.
///
/// Strategy (all on the ~256 px analysis bitmap):
/// 1. **Head from silhouette** — the head is the top lobe of the subject mask.
///    Scan the mask's per-row width profile downward for the neck pinch (a
///    clear local minimum that widens again at the shoulders).
/// 2. **Eyes from contrast** — anime eyes are the highest-contrast, most
///    saturated features in the face band. Score = edge energy × (darkness ∨
///    saturation), split by the head's symmetry axis, weighted-centroid each half.
/// 3. **Mouth from contrast near the axis** below the eyes.
/// 4. Anything that scores too weak falls back to classic anime proportions,
///    lowering `confidence` so the composite can prefer another algorithm.
public struct AnimeFaceEstimator: FaceLayoutEstimating {
    public init() {}

    public func estimateLayout(context: AnalysisContext, subjectMask: FloatPlane) async -> FaceLayout? {
        let bitmap = context.analysis
        let width = bitmap.width
        let height = bitmap.height
        guard width > 8, height > 8 else { return nil }

        // --- 1. Subject extent and per-row width profile -------------------
        var rowSpan = [ClosedRange<Int>?](repeating: nil, count: height)
        var rowWidth = [Float](repeating: 0, count: height)
        var topRow = -1
        var bottomRow = -1
        for y in 0..<height {
            var minX = Int.max
            var maxX = Int.min
            var coverage: Float = 0
            for x in 0..<width where subjectMask[x, y] > 0.5 {
                minX = min(minX, x)
                maxX = max(maxX, x)
                coverage += 1
            }
            if coverage > Float(width) * 0.01 {
                rowSpan[y] = minX...maxX
                rowWidth[y] = coverage
                if topRow < 0 { topRow = y }
                bottomRow = y
            }
        }
        guard topRow >= 0, bottomRow > topRow + 8 else { return nil }
        let subjectHeight = bottomRow - topRow

        // Smooth the width profile so pixel noise doesn't fake a neck pinch.
        var smoothWidth = rowWidth
        for y in 0..<height {
            var sum: Float = 0
            var count: Float = 0
            for offset in -2...2 {
                let yy = y + offset
                guard yy >= 0, yy < height else { continue }
                sum += rowWidth[yy]
                count += 1
            }
            smoothWidth[y] = sum / max(1, count)
        }

        // --- 2. Neck pinch: local minimum that flares again below ----------
        let searchTop = topRow + Int(0.15 * Float(subjectHeight))
        let searchBottom = topRow + Int(0.60 * Float(subjectHeight))
        var neckY = -1
        var bestPinchScore: Float = 0
        var maxWidthAbove: Float = 0
        for y in topRow...min(searchBottom, bottomRow) {
            maxWidthAbove = max(maxWidthAbove, smoothWidth[y])
            guard y >= searchTop else { continue }
            let widthHere = smoothWidth[y]
            guard widthHere > 0, widthHere < maxWidthAbove * 0.9 else { continue }
            // Look for shoulder flare within 20% of subject height below.
            let flareEnd = min(bottomRow, y + Int(0.2 * Float(subjectHeight)))
            var maxBelow: Float = 0
            for yy in y...flareEnd {
                maxBelow = max(maxBelow, smoothWidth[yy])
            }
            let pinch = (maxWidthAbove - widthHere) / maxWidthAbove
            let flare = (maxBelow - widthHere) / max(1, maxWidthAbove)
            let score = pinch + flare
            if flare > 0.08, score > bestPinchScore {
                bestPinchScore = score
                neckY = y
            }
        }
        var headConfidence: Float = 0.55
        if neckY < 0 {
            // No visible neck (bust crop, chin resting on frame edge, ...):
            // assume the head takes the classic ~45% of the visible subject.
            neckY = topRow + Int(0.45 * Float(subjectHeight))
            headConfidence = 0.3
        }

        // --- 3. Head rect: mask extent over the head rows -------------------
        var headMinX = Int.max
        var headMaxX = Int.min
        for y in topRow...max(topRow, neckY) {
            guard let span = rowSpan[y] else { continue }
            headMinX = min(headMinX, span.lowerBound)
            headMaxX = max(headMaxX, span.upperBound)
        }
        guard headMaxX > headMinX else { return nil }
        let headRect = CGRect(
            x: CGFloat(headMinX),
            y: CGFloat(topRow),
            width: CGFloat(headMaxX - headMinX + 1),
            height: CGFloat(neckY - topRow)
        )
        guard headRect.width > 4, headRect.height > 4 else { return nil }

        // Symmetry axis: mask centroid over head rows.
        var axisSum: Float = 0
        var axisWeight: Float = 0
        for y in topRow...neckY {
            guard let span = rowSpan[y] else { continue }
            let center = Float(span.lowerBound + span.upperBound) / 2
            let weight = rowWidth[y]
            axisSum += center * weight
            axisWeight += weight
        }
        let axisX = axisWeight > 0 ? axisSum / axisWeight : Float(headRect.midX)

        // --- 4. Feature scoring planes --------------------------------------
        let luminance = bitmap.luminancePlane()
        let saturation = bitmap.saturationPlane()
        let edges = luminance.boxBlurred(radius: 1).gradientMagnitude()

        func featureScore(x: Int, y: Int) -> Float {
            guard subjectMask[x, y] > 0.5 else { return 0 }
            let contrast = edges[x, y]
            let darkness = 1 - luminance[x, y]
            let vivid = saturation[x, y]
            return contrast * (0.35 + 0.65 * max(darkness, vivid))
        }

        // --- 5. Eyes: symmetric high-contrast blobs in the eye band ---------
        let headH = Float(headRect.height)
        let headW = Float(headRect.width)
        // Clamp both ends so a head touching the frame bottom can't form an
        // invalid ClosedRange below.
        let eyeBandTop = min(height - 1, topRow + Int(0.40 * headH))
        let eyeBandBottom = min(height - 1, topRow + Int(0.78 * headH))
        let insetX = Int(0.10 * headW)

        struct Blob {
            var weight: Float = 0
            var sumX: Float = 0
            var sumY: Float = 0
            var sumXX: Float = 0
            var sumYY: Float = 0
            mutating func accumulate(x: Int, y: Int, score: Float) {
                weight += score
                sumX += Float(x) * score
                sumY += Float(y) * score
                sumXX += Float(x) * Float(x) * score
                sumYY += Float(y) * Float(y) * score
            }
            var centerX: Float { weight > 0 ? sumX / weight : 0 }
            var centerY: Float { weight > 0 ? sumY / weight : 0 }
            var spreadX: Float {
                guard weight > 0 else { return 0 }
                return sqrt(max(0, sumXX / weight - centerX * centerX))
            }
            var spreadY: Float {
                guard weight > 0 else { return 0 }
                return sqrt(max(0, sumYY / weight - centerY * centerY))
            }
        }

        // Pass 1: coarse centroids per half-band. Hair contrast pollutes the
        // spread badly, so a second pass restricted to a window around each
        // coarse centroid re-estimates center and size from local pixels only.
        var leftBlob = Blob()
        var rightBlob = Blob()
        if eyeBandBottom > eyeBandTop {
            for y in eyeBandTop...eyeBandBottom {
                for x in (headMinX + insetX)...max(headMinX + insetX, headMaxX - insetX) {
                    let score = featureScore(x: x, y: y)
                    guard score > 0.02 else { continue }
                    if Float(x) < axisX {
                        leftBlob.accumulate(x: x, y: y, score: score)
                    } else {
                        rightBlob.accumulate(x: x, y: y, score: score)
                    }
                }
            }
        }

        func refined(_ blob: Blob, windowRadiusX: Float, windowRadiusY: Float) -> Blob {
            guard blob.weight > 0 else { return blob }
            var result = Blob()
            let minY = max(0, Int(blob.centerY - windowRadiusY))
            let maxY = min(height - 1, Int(blob.centerY + windowRadiusY))
            let minX = max(0, Int(blob.centerX - windowRadiusX))
            let maxX = min(width - 1, Int(blob.centerX + windowRadiusX))
            guard maxY >= minY, maxX >= minX else { return blob }
            for y in minY...maxY {
                for x in minX...maxX {
                    let score = featureScore(x: x, y: y)
                    guard score > 0.02 else { continue }
                    result.accumulate(x: x, y: y, score: score)
                }
            }
            return result.weight > 0 ? result : blob
        }

        leftBlob = refined(leftBlob, windowRadiusX: 0.16 * headW, windowRadiusY: 0.12 * headH)
        rightBlob = refined(rightBlob, windowRadiusX: 0.16 * headW, windowRadiusY: 0.12 * headH)

        func eyeRect(from blob: Blob, fallbackOffset: Float) -> (CGRect, Float) {
            let minWidth = 0.09 * headW
            let maxWidth = 0.24 * headW
            if blob.weight > 0.5 {
                let eyeWidth = Interpolation.clamp(blob.spreadX * 2.8, minWidth...maxWidth)
                let eyeHeight = Interpolation.clamp(blob.spreadY * 2.8, 0.06 * headH...0.15 * headH)
                let rect = CGRect(
                    x: CGFloat(blob.centerX - eyeWidth / 2),
                    y: CGFloat(blob.centerY - eyeHeight / 2),
                    width: CGFloat(eyeWidth),
                    height: CGFloat(eyeHeight)
                )
                return (rect, min(1, blob.weight / 8))
            }
            // Template: classic anime eye placement.
            let rect = CGRect(
                x: CGFloat(axisX + fallbackOffset * headW - 0.11 * headW),
                y: CGFloat(Float(topRow) + 0.52 * headH),
                width: CGFloat(0.22 * headW),
                height: CGFloat(0.13 * headH)
            )
            return (rect, 0.1)
        }

        var (eyeLeft, eyeLeftConfidence) = eyeRect(from: leftBlob, fallbackOffset: -0.19)
        var (eyeRight, eyeRightConfidence) = eyeRect(from: rightBlob, fallbackOffset: 0.19)

        // Sanity: eyes should sit at a similar height and not overlap the axis
        // by much; otherwise fall back to symmetric placement of the better eye.
        let verticalMismatch = abs(eyeLeft.midY - eyeRight.midY)
        if verticalMismatch > CGFloat(0.14 * headH) {
            if eyeLeftConfidence >= eyeRightConfidence {
                eyeRight.origin.y = eyeLeft.origin.y
                eyeRightConfidence *= 0.7
            } else {
                eyeLeft.origin.y = eyeRight.origin.y
                eyeLeftConfidence *= 0.7
            }
        }
        let eyeConfidence = (eyeLeftConfidence + eyeRightConfidence) / 2

        // --- 6. Mouth: contrast blob near the axis below the eyes -----------
        let eyesBottom = max(eyeLeft.maxY, eyeRight.maxY)
        let mouthTop = min(
            height - 1,
            max(Int(eyesBottom) + Int(0.04 * headH), topRow + Int(0.68 * headH))
        )
        let mouthBottom = min(height - 1, topRow + Int(0.97 * headH))
        let mouthHalfSpan = Int(0.20 * headW)
        var mouthBlob = Blob()
        if mouthBottom > mouthTop {
            for y in mouthTop...mouthBottom {
                for x in max(0, Int(axisX) - mouthHalfSpan)...min(width - 1, Int(axisX) + mouthHalfSpan) {
                    let score = featureScore(x: x, y: y)
                    guard score > 0.02 else { continue }
                    mouthBlob.accumulate(x: x, y: y, score: score)
                }
            }
        }
        mouthBlob = refined(mouthBlob, windowRadiusX: 0.12 * headW, windowRadiusY: 0.08 * headH)

        var mouthConfidence: Float = 0.1
        var mouthRect = CGRect(
            x: CGFloat(axisX - 0.10 * headW),
            y: CGFloat(Float(topRow) + 0.80 * headH),
            width: CGFloat(0.20 * headW),
            height: CGFloat(0.09 * headH)
        )
        if mouthBlob.weight > 0.3 {
            let mouthWidth = Interpolation.clamp(mouthBlob.spreadX * 2.8, 0.08 * headW...0.22 * headW)
            let mouthHeight = Interpolation.clamp(mouthBlob.spreadY * 2.8, 0.04 * headH...0.10 * headH)
            mouthRect = CGRect(
                x: CGFloat(mouthBlob.centerX - mouthWidth / 2),
                y: CGFloat(mouthBlob.centerY - mouthHeight / 2),
                width: CGFloat(mouthWidth),
                height: CGFloat(mouthHeight)
            )
            mouthConfidence = min(1, mouthBlob.weight / 5)
        }

        let confidence = Interpolation.clamp(
            headConfidence * (0.5 + 0.35 * eyeConfidence + 0.15 * mouthConfidence),
            0...1
        )

        return FaceLayout(
            headRect: headRect,
            eyeLeftRect: eyeLeft,
            eyeRightRect: eyeRight,
            mouthRect: mouthRect,
            confidence: confidence
        ).scaled(by: context.scaleToOriginal)
    }
}
