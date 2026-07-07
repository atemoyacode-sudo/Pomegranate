import AppKit
import SwiftUI

struct OfficialCharacterRenderer: View {
    let character: OfficialCharacter
    let expression: OfficialCharacterExpression
    let parameters: MotionParameters
    var displayScale: Double = 1.0
    var animationDate: Date = .now

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let scale = size / 260
            let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height * 0.54)
            let tuned = tunedParameters

            if let artwork = OfficialCharacterArtwork.image(named: character.assetName) {
                OfficialSpriteAnimator(
                    image: artwork,
                    character: character,
                    expression: expression,
                    parameters: tuned,
                    animationDate: animationDate
                )
                .frame(width: 165 * scale * displayScale, height: 246 * scale * displayScale)
                .shadow(color: .black.opacity(0.18), radius: 5 * scale, y: 4 * scale)
                .position(center)
            } else {
                ZStack {
                    bodyLayer(scale: scale)
                        .offset(y: tuned.bodyLift * 0.4 * scale)

                    headGroup(scale: scale, parameters: tuned)
                        .rotationEffect(.degrees(tuned.headTilt * 0.9), anchor: .bottom)
                        .offset(y: (tuned.bodyLift + tuned.headBob) * scale)
                }
                .position(center)
            }
        }
        .aspectRatio(0.78, contentMode: .fit)
        .accessibilityLabel("\(character.name) official character")
    }

    private var tunedParameters: MotionParameters {
        let profile = character.motionProfile
        let expressionMood = expressionOffset
        return MotionParameters(
            state: parameters.state,
            bodyLift: parameters.bodyLift * profile.bounce + expressionMood.bodyLift,
            headTilt: parameters.headTilt * profile.headLag + expressionMood.headTilt,
            headBob: parameters.headBob * profile.bounce + expressionMood.headBob,
            eyeOpen: max(0.06, min(1.2, parameters.eyeOpen + expressionMood.eyeOpen)),
            eyeScale: parameters.eyeScale + expressionMood.eyeScale,
            gazeX: parameters.gazeX * profile.gazeRange + expressionMood.gazeX,
            gazeY: parameters.gazeY * profile.gazeRange + expressionMood.gazeY,
            mouthOpen: max(0.02, min(1.0, parameters.mouthOpen * profile.mouthRange + expressionMood.mouthOpen)),
            mouthSlant: parameters.mouthSlant + expressionMood.mouthSlant,
            browLift: parameters.browLift + expressionMood.browLift,
            cheekWarmth: max(0, min(1, parameters.cheekWarmth + expressionMood.cheekWarmth)),
            isSpeaking: parameters.isSpeaking
        )
    }

    private var expressionOffset: MotionParameters {
        switch expression {
        case .neutral:
            .neutral
        case .happy:
            MotionParameters(state: .idle, bodyLift: -2, headTilt: 1.4, headBob: -1, eyeOpen: 0.05, eyeScale: 1.04, gazeX: 0, gazeY: -0.6, mouthOpen: 0.18, mouthSlant: 0.42, browLift: 1.5, cheekWarmth: 0.35)
        case .awkward:
            MotionParameters(state: .idle, bodyLift: 0.8, headTilt: -4.0, headBob: 0.4, eyeOpen: -0.04, eyeScale: 0.96, gazeX: -3.2, gazeY: 1.0, mouthOpen: 0.05, mouthSlant: -0.3, browLift: -1.2, cheekWarmth: 0.42)
        case .thinking:
            MotionParameters(state: .thinking, bodyLift: 1.0, headTilt: -2.4, headBob: 1.2, eyeOpen: -0.12, eyeScale: 0.98, gazeX: 2.0, gazeY: -2.0, mouthOpen: 0.03, mouthSlant: 0.0, browLift: 2.0, cheekWarmth: 0.12)
        case .surprised:
            MotionParameters(state: .surprised, bodyLift: -4.0, headTilt: 0.0, headBob: -2.0, eyeOpen: 0.2, eyeScale: 1.16, gazeX: 0, gazeY: -1.5, mouthOpen: 0.36, mouthSlant: 0, browLift: 6.0, cheekWarmth: 0.18)
        }
    }

    private func bodyLayer(scale: Double) -> some View {
        ZStack {
            Capsule()
                .fill(character.bodyColor.color)
                .frame(width: 102 * scale, height: 142 * scale)
                .shadow(color: .black.opacity(0.18), radius: 5 * scale, y: 4 * scale)

            RoundedRectangle(cornerRadius: 18 * scale)
                .fill(character.accentColor.color.opacity(0.14))
                .frame(width: 78 * scale, height: 54 * scale)
                .offset(y: 18 * scale)

            arm(side: -1, scale: scale)
            arm(side: 1, scale: scale)

            HStack(spacing: 20 * scale) {
                leg(scale: scale)
                leg(scale: scale)
            }
            .offset(y: 84 * scale)
        }
        .offset(y: 48 * scale)
    }

    private func arm(side: Double, scale: Double) -> some View {
        Capsule()
            .fill(character.bodyColor.color.opacity(0.94))
            .frame(width: 28 * scale, height: 92 * scale)
            .rotationEffect(.degrees(side * -11))
            .offset(x: side * 60 * scale, y: 16 * scale)
    }

    private func leg(scale: Double) -> some View {
        VStack(spacing: 3 * scale) {
            Capsule()
                .fill(character.skinColor.color)
                .frame(width: 18 * scale, height: 48 * scale)
            Capsule()
                .fill(Color.white.opacity(0.9))
                .frame(width: 25 * scale, height: 14 * scale)
        }
    }

    private func headGroup(scale: Double, parameters: MotionParameters) -> some View {
        ZStack {
            hairBack(scale: scale)
            Circle()
                .fill(character.skinColor.color)
                .frame(width: 126 * scale, height: 116 * scale)
                .shadow(color: .black.opacity(0.15), radius: 4 * scale, y: 3 * scale)
            ear(side: -1, scale: scale)
            ear(side: 1, scale: scale)
            hairFront(scale: scale)
            face(scale: scale, parameters: parameters)
        }
        .offset(y: -40 * scale)
    }

    private func hairBack(scale: Double) -> some View {
        RoundedRectangle(cornerRadius: 48 * scale)
            .fill(character.hairColor.color)
            .frame(width: 145 * scale, height: 135 * scale)
            .offset(y: 5 * scale)
    }

    private func hairFront(scale: Double) -> some View {
        ZStack {
            UnevenRoundedRectangle(topLeadingRadius: 58 * scale, bottomLeadingRadius: 18 * scale, bottomTrailingRadius: 18 * scale, topTrailingRadius: 58 * scale)
                .fill(character.hairColor.color)
                .frame(width: 138 * scale, height: 64 * scale)
                .offset(y: -37 * scale)

            ForEach(0..<5) { index in
                Capsule()
                    .fill(character.hairColor.color.opacity(0.96))
                    .frame(width: 22 * scale, height: CGFloat(46 + index % 2 * 10) * scale)
                    .rotationEffect(.degrees(Double(index - 2) * 10))
                    .offset(x: CGFloat(index - 2) * 21 * scale, y: -22 * scale)
            }
        }
    }

    private func ear(side: Double, scale: Double) -> some View {
        Circle()
            .fill(character.skinColor.color.opacity(0.95))
            .frame(width: 22 * scale, height: 28 * scale)
            .offset(x: side * 67 * scale, y: 0)
    }

    private func face(scale: Double, parameters: MotionParameters) -> some View {
        let eyeHeight = max(3, 22 * parameters.eyeOpen) * scale
        let eyeWidth = 20 * parameters.eyeScale * scale
        let gazeX = parameters.gazeX * scale
        let gazeY = parameters.gazeY * scale

        return ZStack {
            cheek(side: -1, scale: scale, warmth: parameters.cheekWarmth)
            cheek(side: 1, scale: scale, warmth: parameters.cheekWarmth)
            brow(side: -1, scale: scale, lift: parameters.browLift)
            brow(side: 1, scale: scale, lift: parameters.browLift)
            eye(side: -1, width: eyeWidth, height: eyeHeight, scale: scale, gazeX: gazeX, gazeY: gazeY)
            eye(side: 1, width: eyeWidth, height: eyeHeight, scale: scale, gazeX: gazeX, gazeY: gazeY)
            mouth(scale: scale, open: parameters.mouthOpen, slant: parameters.mouthSlant)
        }
        .offset(y: 8 * scale)
    }

    private func eye(side: Double, width: Double, height: Double, scale: Double, gazeX: Double, gazeY: Double) -> some View {
        ZStack {
            Capsule()
                .fill(.white)
                .frame(width: width * 1.35, height: max(4 * scale, height * 1.12))
            Circle()
                .fill(character.eyeColor.color)
                .frame(width: width, height: width)
                .offset(x: gazeX * 0.36, y: gazeY * 0.32)
            Circle()
                .fill(.white.opacity(0.78))
                .frame(width: 5 * scale, height: 5 * scale)
                .offset(x: gazeX * 0.36 - 3 * scale, y: gazeY * 0.32 - 4 * scale)
        }
        .frame(width: width * 1.35, height: max(4 * scale, height * 1.12))
        .clipShape(Capsule())
        .offset(x: side * 28 * scale, y: -2 * scale)
    }

    private func brow(side: Double, scale: Double, lift: Double) -> some View {
        Capsule()
            .fill(character.hairColor.color.opacity(0.76))
            .frame(width: 25 * scale, height: 4 * scale)
            .rotationEffect(.degrees(side * -8))
            .offset(x: side * 28 * scale, y: (-22 - lift) * scale)
    }

    private func cheek(side: Double, scale: Double, warmth: Double) -> some View {
        Capsule()
            .fill(character.accentColor.color.opacity(0.12 + warmth * 0.24))
            .frame(width: 27 * scale, height: 11 * scale)
            .offset(x: side * 42 * scale, y: 22 * scale)
    }

    private func mouth(scale: Double, open: Double, slant: Double) -> some View {
        Capsule()
            .fill(character.accentColor.color.opacity(0.84))
            .frame(width: (15 + open * 12) * scale, height: (4 + open * 22) * scale)
            .rotationEffect(.degrees(slant * 12))
            .offset(y: 28 * scale)
    }
}

private struct OfficialSpriteAnimator: View {
    let image: NSImage
    let character: OfficialCharacter
    let expression: OfficialCharacterExpression
    let parameters: MotionParameters
    let animationDate: Date

    var body: some View {
        frameView(at: animationDate)
            .aspectRatio(390 / 900, contentMode: .fit)
    }

    private func frameView(at date: Date) -> some View {
        let time = date.timeIntervalSinceReferenceDate
        let clip = OfficialSpriteTimeline.clip(for: expression, parameters: parameters)
        let frameIndex = OfficialSpriteTimeline.frameIndex(for: clip, at: time)
        let nextFrameIndex = OfficialSpriteTimeline.nextFrameIndex(for: clip, at: time)
        let progress = OfficialSpriteTimeline.frameProgress(for: clip, at: time)
        let frame = spriteFrame(for: clip, frameIndex: frameIndex, at: time)
        let nextFrame = spriteFrame(for: clip, frameIndex: nextFrameIndex, at: time)

        return OfficialSpriteFrameView(
            image: image,
            nextImage: nil,
            character: character,
            frame: frame,
            nextFrame: nextFrame,
            progress: progress,
            parameters: parameters,
            usesBakedFrame: false
        )
    }

    private func spriteFrame(for clip: OfficialSpriteClip, frameIndex: Int, at time: TimeInterval) -> OfficialSpriteFrame {
        var frame = clip.frames.isEmpty ? OfficialSpriteFrame() : clip.frames[frameIndex]
        frame.blink = max(
            frame.blink,
            OfficialSpriteTimeline.blinkAmount(at: time, parameters: parameters)
        )

        let audioMouth = max(0, min(1, parameters.mouthOpen))
        frame.mouth = max(frame.mouth, clip == .talk ? audioMouth : 0)
        return frame
    }
}

private struct OfficialSpriteFrameView: View {
    let image: NSImage
    let nextImage: NSImage?
    let character: OfficialCharacter
    let frame: OfficialSpriteFrame
    let nextFrame: OfficialSpriteFrame
    let progress: Double
    let parameters: MotionParameters
    let usesBakedFrame: Bool

    var body: some View {
        GeometryReader { proxy in
            let imageRect = fittedImageRect(in: CGRect(origin: .zero, size: proxy.size))
            let blendedFrame = usesBakedFrame ? frame : frame.interpolated(to: nextFrame, progress: progress)
            let y = usesBakedFrame ? clamped(parameters.bodyLift, range: -4...4) * 0.025 : blendedFrame.y + parameters.bodyLift * 0.16
            let rotation = usesBakedFrame ? clamped(parameters.headTilt, range: -8...8) * 0.004 : blendedFrame.rotation + parameters.headTilt * 0.08

            ZStack {
                ZStack {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .opacity(usesBakedFrame && nextImage != nil ? 1 - progress : 1)

                    if !usesBakedFrame {
                        eyeLifeOverlay(in: imageRect, frame: blendedFrame)

                        eyelidOverlay(in: imageRect, blink: blendedFrame.blink)

                        mouthLifeOverlay(in: imageRect, mouth: blendedFrame.mouth)
                    }
                }
                .scaleEffect(x: usesBakedFrame ? 1 : blendedFrame.scaleX, y: usesBakedFrame ? 1 : blendedFrame.scaleY, anchor: .bottom)
                .rotationEffect(.degrees(rotation), anchor: .bottom)
                .offset(y: y)

                if usesBakedFrame, let nextImage {
                    Image(nsImage: nextImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .rotationEffect(.degrees(rotation), anchor: .bottom)
                        .offset(y: y)
                        .opacity(progress)
                }

                if !usesBakedFrame, blendedFrame.sparkle > 0 {
                    sparkleOverlay(in: imageRect, amount: blendedFrame.sparkle)
                        .scaleEffect(x: blendedFrame.scaleX, y: blendedFrame.scaleY, anchor: .bottom)
                        .rotationEffect(.degrees(rotation), anchor: .bottom)
                        .offset(y: y)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func clamped(_ value: Double, range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    private func fittedImageRect(in bounds: CGRect) -> CGRect {
        let imageAspect = 390.0 / 900.0
        let boundsAspect = bounds.width / max(1, bounds.height)

        if boundsAspect > imageAspect {
            let width = bounds.height * imageAspect
            return CGRect(
                x: bounds.midX - width / 2,
                y: bounds.minY,
                width: width,
                height: bounds.height
            )
        }

        let height = bounds.width / imageAspect
        return CGRect(
            x: bounds.minX,
            y: bounds.midY - height / 2,
            width: bounds.width,
            height: height
        )
    }

    private func eyelidOverlay(in rect: CGRect, blink: Double) -> some View {
        let opacity = max(0, min(1, blink))
        let left = eyeCenter(left: true, in: rect, gaze: .zero)
        let right = eyeCenter(left: false, in: rect, gaze: .zero)
        let eyeSize = rect.width * character.faceOverlayProfile.eyeSize.width

        return ZStack {
            eyelid(at: left, width: eyeSize, blink: opacity)
            eyelid(at: right, width: eyeSize, blink: opacity)
        }
    }

    private func eyelid(at center: CGPoint, width: CGFloat, blink: Double) -> some View {
        Capsule()
            .fill(character.skinColor.color.opacity(0.86))
            .frame(width: width, height: max(0.5, width * 0.26 * blink))
            .position(center)
            .opacity(blink)
    }

    private func eyeLifeOverlay(in rect: CGRect, frame: OfficialSpriteFrame) -> some View {
        let profile = character.faceOverlayProfile
        let gaze = CGPoint(
            x: parameters.gazeX * 0.0026 + frame.gaze.x * 0.0035,
            y: parameters.gazeY * 0.0020 + frame.gaze.y * 0.0025
        )
        let left = eyeCenter(left: true, in: rect, gaze: gaze)
        let right = eyeCenter(left: false, in: rect, gaze: gaze)
        let tintWidth = max(4.0, rect.width * profile.eyeSize.width * 0.48)
        let tintHeight = max(4.0, rect.height * profile.eyeSize.height * 0.36)
        let glintSize = max(2.0, tintWidth * 0.36)
        let activity = max(0, min(1, 0.40 + abs(parameters.gazeX) * 0.035 + abs(parameters.gazeY) * 0.030))

        return ZStack {
            eyeGlint(at: left, tintWidth: tintWidth, tintHeight: tintHeight, glintSize: glintSize, activity: activity)
            eyeGlint(at: right, tintWidth: tintWidth, tintHeight: tintHeight, glintSize: glintSize, activity: activity)
        }
    }

    private func eyeGlint(at center: CGPoint, tintWidth: Double, tintHeight: Double, glintSize: Double, activity: Double) -> some View {
        ZStack {
            Ellipse()
                .fill(character.eyeColor.color.opacity(0.12 * activity))
                .frame(width: tintWidth, height: tintHeight)
                .offset(x: tintWidth * 0.08, y: tintHeight * 0.06)
            Circle()
                .fill(.white.opacity(0.50 + activity * 0.20))
                .frame(width: glintSize, height: glintSize)
                .offset(x: -glintSize * 0.55, y: -glintSize * 0.75)
        }
        .position(center)
        .allowsHitTesting(false)
    }

    private func mouthLifeOverlay(in rect: CGRect, mouth: Double) -> some View {
        let open = max(0, min(1, mouth))
        let profile = character.faceOverlayProfile
        let activity = max(0, min(1, (open - 0.04) / 0.58))
        let center = CGPoint(
            x: rect.minX + rect.width * profile.mouth.x,
            y: rect.minY + rect.height * profile.mouth.y
        )
        let width = rect.width * profile.mouthSize.width * (1.0 + CGFloat(open) * 0.52)
        let height = max(1.0, rect.height * (profile.mouthSize.height + CGFloat(open) * 0.016))

        return Capsule()
            .fill(character.accentColor.color.opacity(0.20 + activity * 0.34))
            .overlay(
                Capsule()
                    .stroke(Color.white.opacity(0.22), lineWidth: 0.6)
            )
            .frame(width: width, height: height)
            .position(center)
            .opacity(0.18 + activity * 0.72)
    }

    private func sparkleOverlay(in rect: CGRect, amount: Double) -> some View {
        Image(systemName: "sparkles")
            .font(.system(size: max(8, rect.width * 0.07), weight: .semibold))
            .foregroundStyle(character.accentColor.color.opacity(0.62 * amount))
            .position(x: rect.width * 0.63, y: rect.height * 0.18)
    }

    private func eyeCenter(left: Bool, in rect: CGRect, gaze: CGPoint) -> CGPoint {
        let profile = character.faceOverlayProfile
        let point = left ? profile.leftEye : profile.rightEye
        return CGPoint(
            x: rect.minX + rect.width * (point.x + gaze.x),
            y: rect.minY + rect.height * (point.y + gaze.y)
        )
    }
}
