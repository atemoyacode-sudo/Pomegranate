import CoreGraphics
import Foundation
import simd
import Testing

@testable import Arils

/// Same synthetic character as the rig tests (duplicated: test targets can't
/// share sources without an extra utility target).
private func syntheticCharacterImage() -> CGImage {
    var bitmap = Bitmap(width: 200, height: 260)
    let skin = SIMD4<Float>(0.98, 0.86, 0.76, 1)
    let shirt = SIMD4<Float>(0.55, 0.65, 0.9, 1)
    let dark = SIMD4<Float>(0.15, 0.2, 0.45, 1)

    func fillEllipse(cx: Float, cy: Float, rx: Float, ry: Float, color: SIMD4<Float>) {
        for y in 0..<bitmap.height {
            for x in 0..<bitmap.width {
                let dx = (Float(x) - cx) / rx
                let dy = (Float(y) - cy) / ry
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

    fillRect(CGRect(x: 30, y: 140, width: 140, height: 110), color: shirt)
    fillRect(CGRect(x: 85, y: 120, width: 30, height: 25), color: skin)
    fillEllipse(cx: 100, cy: 70, rx: 55, ry: 55, color: skin)
    fillEllipse(cx: 75, cy: 85, rx: 12, ry: 8, color: dark)
    fillEllipse(cx: 125, cy: 85, rx: 12, ry: 8, color: dark)
    fillEllipse(cx: 100, cy: 115, rx: 10, ry: 4, color: SIMD4(0.6, 0.2, 0.2, 1))
    return bitmap.cgImage()!
}

@Test @MainActor func engineRigsAndAnimatesFromASingleImage() async throws {
    let engine = try await CharacterEngine.make(image: syntheticCharacterImage())

    let first = engine.parameters(at: 0)
    #expect(first[.eyeLeftOpen] != nil)
    #expect(first[.breath] != nil)

    // Advancing time produces motion.
    var time = 0.0
    var breaths: [Float] = []
    while time < 6 {
        breaths.append(engine.parameters(at: time)[.breath]!)
        time += 1.0 / 60.0
    }
    #expect(breaths.max()! - breaths.min()! > 0.3)
}

@Test @MainActor func speakingWithoutAudioStillMovesTheMouth() async throws {
    let engine = try await CharacterEngine.make(image: syntheticCharacterImage())
    engine.isSpeaking = true
    var opens: [Float] = []
    var time = 0.0
    while time < 4 {
        opens.append(engine.parameters(at: time)[.mouthOpen]!)
        time += 1.0 / 60.0
    }
    #expect(opens.max()! > 0.2)
}

@Test @MainActor func archiveRoundTripsThroughTheEngine() async throws {
    let original = try await CharacterEngine.make(image: syntheticCharacterImage())
    let data = try original.archiveData()
    let restored = try CharacterEngine(archiveData: data)
    #expect(restored.avatar.rig == original.avatar.rig)
    #expect(restored.parameters(at: 0)[.eyeLeftOpen] != nil)
}

@Test @MainActor func speechTimelineAnalysisWorksThroughTheFacade() async throws {
    let engine = try await CharacterEngine.make(image: syntheticCharacterImage())
    let sampleRate = 24_000.0
    let samples = (0..<24_000).map { index in
        0.4 * Float(sin(2.0 * .pi * 300 * Double(index) / sampleRate))
    }
    let frames = engine.analyzeSpeechTimeline(samples: samples, sampleRate: sampleRate)
    #expect(frames.count == 60)
    #expect(frames[30].open > 0.5)
}
