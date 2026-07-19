import CoreGraphics
import Foundation
import simd

import ArilsCore

/// Per-part textures cut from the source image (each cropped to its part rect).
public struct ExtractedLayers: Sendable {
    public var body: Bitmap
    public var neckSeam: Bitmap
    public var head: Bitmap
    public var eyeLeft: Bitmap
    public var eyeRight: Bitmap
    public var mouth: Bitmap
}

/// Cuts the source image into part layers and repairs everything a moving part
/// would reveal:
/// - the body keeps a low-frequency collar and slim side underpaint where the
///   head was, while an original-image seam patch bridges that fallback and the
///   moving head without ML-generated pixels;
/// - the head gets diffusion-inpainted skin behind the eyes and mouth, so
///   blinking and speech reveal skin instead of transparency;
/// - eye/mouth cutouts get feathered edges so they blend while moving.
public enum LayerFactory {
    /// Builds the bounded mask an optional ML backend may repair. Coverage is
    /// derived from the maximum supported yaw/pitch displacement rather than a
    /// fixed-width rectangle. A safety overlap keeps the mask's straight edge
    /// hidden underneath the head at every intermediate pose; the face itself
    /// is never handed to the model for wholesale regeneration.
    public static func occlusionInpaintingRequest(
        source: Bitmap,
        subjectMask: FloatPlane,
        plan: PartPlan,
        sharpenMaskEdges: Bool = false
    ) -> OcclusionInpaintingRequest? {
        guard let sourceImage = source.cgImage(), source.width > 1, source.height > 1 else {
            return nil
        }

        var maskImage = Bitmap(width: source.width, height: source.height)
        var containsRepairPixels = false
        for y in 0..<source.height {
            for x in 0..<source.width {
                let rawMask = subjectMask.sample(
                    u: Float(x) / Float(source.width - 1),
                    v: Float(y) / Float(source.height - 1)
                )
                let subject = sharpenMaskEdges
                    ? Interpolation.smoothstep(0.55, 0.9, rawMask)
                    : rawMask
                let weights = underpaintWeights(x: x, y: y, plan: plan)
                let shouldRepair = subject > 0.08 && max(weights.collar, weights.side) > 0.02
                maskImage.setRGBA(
                    x: x,
                    y: y,
                    shouldRepair ? SIMD4(repeating: 1) : SIMD4(0, 0, 0, 1)
                )
                containsRepairPixels = containsRepairPixels || shouldRepair
            }
        }
        guard containsRepairPixels, let mask = maskImage.cgImage() else { return nil }
        return OcclusionInpaintingRequest(sourceImage: sourceImage, maskImage: mask)
    }

    /// - Parameter sharpenMaskEdges: pass true for *estimated* masks (Vision
    ///   segmentation of an opaque image). Their soft edges include background
    ///   pixels, so a gentle cut would leave a bright fringe around the
    ///   character; a steep remap makes edge pixels commit to in or out.
    ///   Keep false for real alpha channels, whose anti-aliasing is correct.
    public static func extract(
        source: Bitmap,
        subjectMask: FloatPlane,
        plan: PartPlan,
        sharpenMaskEdges: Bool = false,
        inpaintedSource: Bitmap? = nil
    ) -> ExtractedLayers {
        let width = source.width
        let height = source.height

        func maskValue(x: Int, y: Int) -> Float {
            guard width > 1, height > 1 else { return 0 }
            let raw = subjectMask.sample(
                u: Float(x) / Float(width - 1),
                v: Float(y) / Float(height - 1)
            )
            return sharpenMaskEdges ? Interpolation.smoothstep(0.55, 0.9, raw) : raw
        }

        let neckY = Int(plan.neckY)
        let headMinX = Int(plan.headRect.minX)
        let headMaxX = Int(plan.headRect.maxX)

        /// Head-cut predicate: subject pixels above the neck line within the
        /// head's horizontal span belong to the head layer.
        func isHeadZone(x: Int, y: Int) -> Bool {
            y < neckY && x >= headMinX && x < headMaxX
        }

        // --- Body layer -----------------------------------------------------
        var body = source.cropped(to: plan.subjectRect)
        let bodyOriginX = max(0, Int(plan.subjectRect.minX))
        let bodyOriginY = max(0, Int(plan.subjectRect.minY))

        // A single broad palette per repair region avoids the old per-column
        // mirrored sampling. That old path preserved vertical hair/collar
        // stripes and turned them into visible blocky "mosaic" columns when
        // the head moved.
        func averagedSubjectColor(in rect: CGRect, fallback: SIMD4<Float>) -> SIMD4<Float> {
            let minX = max(0, Int(rect.minX))
            let minY = max(0, Int(rect.minY))
            let maxX = min(width, Int(rect.maxX.rounded(.up)))
            let maxY = min(height, Int(rect.maxY.rounded(.up)))
            guard minX < maxX, minY < maxY else { return fallback }
            var sum = SIMD4<Float>.zero
            var count: Float = 0
            for yy in minY..<maxY {
                for xx in minX..<maxX {
                    guard maskValue(x: xx, y: yy) > 0.3 else { continue }
                    let pixel = source.rgba(x: xx, y: yy)
                    guard pixel.w > 0.02 else { continue }
                    sum += SIMD4(pixel.x / pixel.w, pixel.y / pixel.w, pixel.z / pixel.w, 1)
                    count += 1
                }
            }
            return count > 0 ? sum / count : fallback
        }

        let broadFallback = averagedSubjectColor(
            in: CGRect(
                x: plan.headRect.midX - plan.headRect.width * 0.28,
                y: plan.neckY - plan.collarHeight,
                width: plan.headRect.width * 0.56,
                height: plan.collarHeight * 2.5
            ),
            fallback: SIMD4(0.5, 0.5, 0.5, 1)
        )
        let centerPalette = averagedSubjectColor(
            in: CGRect(
                x: plan.headRect.midX - max(plan.mouthRect.width, plan.headRect.width * 0.18),
                y: plan.neckY,
                width: max(plan.mouthRect.width * 2, plan.headRect.width * 0.36),
                height: plan.collarHeight * 1.5
            ),
            fallback: broadFallback
        )
        let sidePaletteWidth = max(CGFloat(4), plan.headRect.width * 0.16)
        let leftPalette = averagedSubjectColor(
            in: CGRect(
                x: plan.headRect.minX,
                y: plan.headRect.minY,
                width: sidePaletteWidth,
                height: plan.headRect.height
            ),
            fallback: broadFallback
        )
        let rightPalette = averagedSubjectColor(
            in: CGRect(
                x: plan.headRect.maxX - sidePaletteWidth,
                y: plan.headRect.minY,
                width: sidePaletteWidth,
                height: plan.headRect.height
            ),
            fallback: broadFallback
        )

        func premultiplied(_ color: SIMD4<Float>, alpha: Float) -> SIMD4<Float> {
            let sourceAlpha = max(0.001, color.w)
            let safeAlpha = min(max(alpha, 0), 1)
            return SIMD4(
                color.x / sourceAlpha * safeAlpha,
                color.y / sourceAlpha * safeAlpha,
                color.z / sourceAlpha * safeAlpha,
                safeAlpha
            )
        }

        for y in 0..<body.height {
            let sourceY = bodyOriginY + y
            for x in 0..<body.width {
                let sourceX = bodyOriginX + x
                let mask = maskValue(x: sourceX, y: sourceY)
                if mask <= 0.02 {
                    body.setRGBA(x: x, y: y, .zero)
                    continue
                }
                if mask < 0.98 {
                    body.scaleAlpha(x: x, y: y, by: mask)
                }
                guard isHeadZone(x: sourceX, y: sourceY) else { continue }

                let weights = Self.underpaintWeights(x: sourceX, y: sourceY, plan: plan)
                guard weights.collar > 0.001 || weights.side > 0.001 else {
                    body.setRGBA(x: x, y: y, .zero)
                    continue
                }

                let belowY = min(height - 1, neckY + 1)
                let belowMask = maskValue(x: sourceX, y: belowY)
                // Preserve meaningful soft alpha below the neck, but do not
                // let a gap in that row punch a new hole into the repair.
                let collarSupport = belowMask > 0.3 ? belowMask : mask
                let repairAlpha = max(
                    weights.collar * collarSupport,
                    weights.side * mask
                )
                guard repairAlpha > 0.01 else {
                    body.setRGBA(x: x, y: y, .zero)
                    continue
                }

                let sidePalette = sourceX < Int(plan.headRect.midX) ? leftPalette : rightPalette
                let fallbackMix = weights.collar / max(0.001, weights.collar + weights.side)
                let fallbackColor = sidePalette + (centerPalette - sidePalette) * fallbackMix
                let generatedColor: SIMD4<Float>?
                if let inpaintedSource,
                   inpaintedSource.width == width,
                   inpaintedSource.height == height {
                    generatedColor = inpaintedSource.rgba(x: sourceX, y: sourceY)
                } else {
                    generatedColor = nil
                }
                body.setRGBA(
                    x: x,
                    y: y,
                    premultiplied(generatedColor ?? fallbackColor, alpha: repairAlpha)
                )
            }
        }

        // --- Head layer -----------------------------------------------------
        var head = source.cropped(to: plan.headRect)
        let headOriginX = max(0, Int(plan.headRect.minX))
        let headOriginY = max(0, Int(plan.headRect.minY))
        let horizontalGutterColumns = max(2, min(6, head.width / 60))
        for y in 0..<head.height {
            let sourceY = headOriginY + y
            for x in 0..<head.width {
                let sourceX = headOriginX + x
                if sourceY >= neckY {
                    head.setRGBA(x: x, y: y, .zero)
                    continue
                }
                let mask = maskValue(x: sourceX, y: sourceY)
                if mask <= 0.02 {
                    head.setRGBA(x: x, y: y, .zero)
                } else if mask < 0.98 {
                    head.scaleAlpha(x: x, y: y, by: mask)
                }
                let edgeDistance = Float(min(x, head.width - 1 - x))
                let edgeFade = Interpolation.smoothstep(
                    0,
                    Float(horizontalGutterColumns),
                    edgeDistance
                )
                if edgeFade < 1 {
                    head.scaleAlpha(x: x, y: y, by: edgeFade)
                }
            }
        }
        // Soften the neck cut line slightly (the collar fill sits underneath).
        let featherRows = max(2, head.height / 50)
        for row in 0..<featherRows {
            let y = head.height - 1 - row
            guard y >= 0 else { break }
            let factor = 0.35 + 0.65 * Float(row) / Float(featherRows)
            for x in 0..<head.width {
                head.scaleAlpha(x: x, y: y, by: factor)
            }
        }

        // --- Original-image neck seam ---------------------------------------
        // This patch sits above the synthesized backing but below the head. Its
        // upper half deforms toward the head while the neck row stays fixed, so
        // the visible transition always comes from real source pixels instead
        // of the rectangular palette repair underneath.
        let neckSeamRect = plan.neckSeamRect
        var neckSeam = source.cropped(to: neckSeamRect)
        let seamOriginX = max(0, Int(neckSeamRect.minX))
        let seamOriginY = max(0, Int(neckSeamRect.minY))
        for y in 0..<neckSeam.height {
            let v = neckSeam.height > 1 ? Float(y) / Float(neckSeam.height - 1) : 0
            for x in 0..<neckSeam.width {
                let u = neckSeam.width > 1 ? Float(x) / Float(neckSeam.width - 1) : 0
                let subject = maskValue(x: seamOriginX + x, y: seamOriginY + y)
                let edgeFade = Interpolation.smoothstep(0, 0.06, u)
                    * Interpolation.smoothstep(0, 0.06, 1 - u)
                    * Interpolation.smoothstep(0, 0.10, v)
                    * Interpolation.smoothstep(0, 0.10, 1 - v)
                let factor = min(subject, edgeFade)
                if factor <= 0.02 {
                    neckSeam.setRGBA(x: x, y: y, .zero)
                } else if factor < 0.98 {
                    neckSeam.scaleAlpha(x: x, y: y, by: factor)
                }
            }
        }

        // Inpaint skin behind the eyes and mouth on the head layer. The hole is
        // slightly smaller than the cutout rect: the feathered feature layer
        // covers its own edges at rest, so only the interior (revealed while
        // blinking / opening) needs synthesized skin — smaller holes mean less
        // visible smearing when the estimate ran wide.
        func inpaintEllipse(rect fullRect: CGRect) {
            let rect = fullRect.insetBy(dx: fullRect.width * 0.075, dy: fullRect.height * 0.075)
            let local = CGRect(
                x: rect.minX - CGFloat(headOriginX),
                y: rect.minY - CGFloat(headOriginY),
                width: rect.width,
                height: rect.height
            )
            // Give the solver context beyond the hole itself — clamped to the
            // layer, because HoleFiller clamps too and the hole predicate's
            // coordinates are relative to the *clamped* origin.
            let layerBounds = CGRect(x: 0, y: 0, width: head.width, height: head.height)
            let context = local
                .insetBy(dx: -local.width * 0.4, dy: -local.height * 0.4)
                .intersection(layerBounds)
            guard !context.isNull, !context.isEmpty else { return }
            let clampedOrigin = SIMD2(Float(Int(context.minX)), Float(Int(context.minY)))
            let holeCenterX = Float(local.midX) - clampedOrigin.x
            let holeCenterY = Float(local.midY) - clampedOrigin.y
            let radiusX = Float(local.width) / 2
            let radiusY = Float(local.height) / 2
            guard radiusX > 1, radiusY > 1 else { return }
            HoleFiller.fillHole(in: &head, region: context) { x, y in
                let dx = (Float(x) - holeCenterX) / radiusX
                let dy = (Float(y) - holeCenterY) / radiusY
                return dx * dx + dy * dy <= 1
            }
        }
        inpaintEllipse(rect: plan.eyeLeftRect)
        inpaintEllipse(rect: plan.eyeRightRect)
        inpaintEllipse(rect: plan.mouthRect)

        // --- Feature cutouts --------------------------------------------------
        func featureLayer(rect: CGRect, feather: Float) -> Bitmap {
            var layer = source.cropped(to: rect)
            let originX = max(0, Int(rect.minX))
            let originY = max(0, Int(rect.minY))
            for y in 0..<layer.height {
                let v = layer.height > 1 ? Float(y) / Float(layer.height - 1) : 0
                for x in 0..<layer.width {
                    let u = layer.width > 1 ? Float(x) / Float(layer.width - 1) : 0
                    let mask = maskValue(x: originX + x, y: originY + y)
                    let edgeFade = Interpolation.smoothstep(0, feather, u)
                        * Interpolation.smoothstep(0, feather, 1 - u)
                        * Interpolation.smoothstep(0, feather, v)
                        * Interpolation.smoothstep(0, feather, 1 - v)
                    let factor = min(mask, edgeFade)
                    if factor < 1 {
                        layer.scaleAlpha(x: x, y: y, by: factor)
                    }
                }
            }
            return layer
        }

        return ExtractedLayers(
            body: body,
            neckSeam: neckSeam,
            head: head,
            eyeLeft: featureLayer(rect: plan.eyeLeftRect, feather: 0.16),
            eyeRight: featureLayer(rect: plan.eyeRightRect, feather: 0.16),
            mouth: featureLayer(rect: plan.mouthRect, feather: 0.2)
        )
    }

    /// Returns independent collar and side-reveal weights in 0...1 for a
    /// source-space pixel. Keeping this geometry shared guarantees the ML mask
    /// and the compositor apply exactly the same bounded repair area.
    static func underpaintEnvelope(for plan: PartPlan) -> HeadDisocclusionEnvelope {
        HeadDisocclusionEnvelope.supported(plan: plan)
    }

    static func underpaintWeights(
        x: Int,
        y: Int,
        plan: PartPlan
    ) -> (collar: Float, side: Float) {
        let px = Float(x)
        let py = Float(y)
        let minX = Float(plan.headRect.minX)
        let maxX = Float(plan.headRect.maxX)
        let minY = Float(plan.headRect.minY)
        let neckY = Float(plan.neckY)
        guard px >= minX, px < maxX, py >= minY, py < neckY else {
            return (0, 0)
        }

        let headWidth = max(1, maxX - minX)
        let envelope = underpaintEnvelope(for: plan)
        let edgeDistance = min(px - minX, maxX - px)
        let side: Float
        if edgeDistance <= envelope.horizontalOpaqueDepth {
            side = 1
        } else if edgeDistance < envelope.horizontalExtent {
            side = 1 - Interpolation.smoothstep(
                envelope.horizontalOpaqueDepth,
                envelope.horizontalExtent,
                edgeDistance
            )
        } else {
            side = 0
        }

        let collarHeight = max(2, Float(plan.collarHeight))
        let depth = neckY - py
        let halfWidth = min(
            headWidth * 0.34,
            max(Float(plan.mouthRect.width) * 1.35, headWidth * 0.20)
        )
        let horizontalDistance = abs(px - Float(plan.headRect.midX))
        let horizontal = max(0, 1 - horizontalDistance / max(1, halfWidth))
        let horizontalFade = Interpolation.smoothstep(0, 0.28, horizontal)
        // Preserve the proven curved collar grade at ordinary sizes. If the
        // supported pitch can expose farther, only extend its hidden tail; the
        // original source neckSeam remains the visible transition at rest.
        let originalHeight = collarHeight * (0.60 + 0.40 * horizontal)
        let localExtent = max(originalHeight, envelope.verticalExtent)
        let vertical = depth <= localExtent
            ? Interpolation.smoothstep(0, 0.35, 1 - depth / max(1, localExtent))
            : 0
        return (horizontalFade * vertical, side)
    }
}
