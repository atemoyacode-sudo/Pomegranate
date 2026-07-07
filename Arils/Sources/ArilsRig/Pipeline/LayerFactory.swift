import CoreGraphics
import Foundation
import simd

import ArilsCore

/// Per-part textures cut from the source image (each cropped to its part rect).
public struct ExtractedLayers: Sendable {
    public var body: Bitmap
    public var head: Bitmap
    public var eyeLeft: Bitmap
    public var eyeRight: Bitmap
    public var mouth: Bitmap
}

/// Cuts the source image into part layers and repairs everything a moving part
/// would reveal:
/// - the body keeps a smeared "collar" where the head was, so head motion
///   never uncovers a hole above the shoulders;
/// - the head gets diffusion-inpainted skin behind the eyes and mouth, so
///   blinking and speech reveal skin instead of transparency;
/// - eye/mouth cutouts get feathered edges so they blend while moving.
public enum LayerFactory {
    /// - Parameter sharpenMaskEdges: pass true for *estimated* masks (Vision
    ///   segmentation of an opaque image). Their soft edges include background
    ///   pixels, so a gentle cut would leave a bright fringe around the
    ///   character; a steep remap makes edge pixels commit to in or out.
    ///   Keep false for real alpha channels, whose anti-aliasing is correct.
    public static func extract(
        source: Bitmap,
        subjectMask: FloatPlane,
        plan: PartPlan,
        sharpenMaskEdges: Bool = false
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
            y < neckY && x >= headMinX && x <= headMaxX
        }

        // --- Body layer -----------------------------------------------------
        var body = source.cropped(to: plan.subjectRect)
        let bodyOriginX = max(0, Int(plan.subjectRect.minX))
        let bodyOriginY = max(0, Int(plan.subjectRect.minY))
        let collarHeight = max(2, Int(plan.collarHeight))
        let collarTop = neckY - collarHeight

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

                if sourceY >= collarTop {
                    // Collar band: smear body color upward from below the neck
                    // (mirrored sample) so a tilting head reveals plausible
                    // pixels instead of a hole.
                    let depth = neckY - sourceY // 0 at neck, collarHeight at top
                    let mirroredY = min(height - 1, neckY + 1 + depth / 2)
                    var fill = source.sample(x: Float(sourceX), y: Float(mirroredY))
                    let fillMask = maskValue(x: sourceX, y: mirroredY)
                    if fillMask <= 0.3 {
                        // Nothing below the neck at this column (hair beside
                        // the shoulders): keep the original pixel instead.
                        continue
                    }
                    // Fade the collar out toward its top edge.
                    let fade = Interpolation.smoothstep(0, 0.55, 1 - Float(depth) / Float(collarHeight))
                    fill *= fade
                    body.setRGBA(x: x, y: y, fill)
                } else {
                    body.setRGBA(x: x, y: y, .zero)
                }
            }
        }

        // --- Head layer -----------------------------------------------------
        var head = source.cropped(to: plan.headRect)
        let headOriginX = max(0, Int(plan.headRect.minX))
        let headOriginY = max(0, Int(plan.headRect.minY))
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
            head: head,
            eyeLeft: featureLayer(rect: plan.eyeLeftRect, feather: 0.16),
            eyeRight: featureLayer(rect: plan.eyeRightRect, feather: 0.16),
            mouth: featureLayer(rect: plan.mouthRect, feather: 0.2)
        )
    }
}
