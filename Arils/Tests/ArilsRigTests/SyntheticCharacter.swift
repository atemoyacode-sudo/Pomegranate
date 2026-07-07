import CoreGraphics
import Foundation
import simd

@testable import ArilsRig

/// Draws a minimal anime-ish character on a transparent background: a round
/// skin-colored head with a neck pinch, wider shoulders, two dark eyes, and a
/// dark mouth. Enough structure for the silhouette + contrast heuristics.
enum SyntheticCharacter {
    static let size = (width: 200, height: 260)
    static let headCenter = SIMD2<Float>(100, 70)
    static let headRadius: Float = 55
    static let eyeLeftCenter = SIMD2<Float>(75, 85)
    static let eyeRightCenter = SIMD2<Float>(125, 85)
    static let mouthCenter = SIMD2<Float>(100, 115)

    static func bitmap() -> Bitmap {
        var bitmap = Bitmap(width: size.width, height: size.height)
        let skin = SIMD4<Float>(0.98, 0.86, 0.76, 1)
        let shirt = SIMD4<Float>(0.55, 0.65, 0.9, 1)
        let eyeColor = SIMD4<Float>(0.15, 0.2, 0.45, 1)
        let mouthColor = SIMD4<Float>(0.6, 0.2, 0.2, 1)

        func fillEllipse(center: SIMD2<Float>, radiusX: Float, radiusY: Float, color: SIMD4<Float>) {
            for y in 0..<size.height {
                for x in 0..<size.width {
                    let dx = (Float(x) - center.x) / radiusX
                    let dy = (Float(y) - center.y) / radiusY
                    if dx * dx + dy * dy <= 1 {
                        bitmap.setRGBA(x: x, y: y, color)
                    }
                }
            }
        }

        func fillRect(_ rect: CGRect, color: SIMD4<Float>) {
            for y in Int(rect.minY)..<Int(rect.maxY) {
                for x in Int(rect.minX)..<Int(rect.maxX) {
                    bitmap.setRGBA(x: x, y: y, color)
                }
            }
        }

        // Shoulders/torso, neck, head, features — painter's order.
        fillRect(CGRect(x: 30, y: 140, width: 140, height: 110), color: shirt)
        fillRect(CGRect(x: 85, y: 120, width: 30, height: 25), color: skin)
        fillEllipse(center: headCenter, radiusX: headRadius, radiusY: headRadius, color: skin)
        fillEllipse(center: eyeLeftCenter, radiusX: 12, radiusY: 8, color: eyeColor)
        fillEllipse(center: eyeRightCenter, radiusX: 12, radiusY: 8, color: eyeColor)
        fillEllipse(center: mouthCenter, radiusX: 10, radiusY: 4, color: mouthColor)
        return bitmap
    }

    static func cgImage() -> CGImage {
        bitmap().cgImage()!
    }
}
