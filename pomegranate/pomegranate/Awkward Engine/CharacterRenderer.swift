import SwiftUI

struct CharacterRenderer: View {
    let parameters: MotionParameters

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 300
            let center = CGPoint(x: size.width / 2, y: size.height / 2 + 22 + parameters.bodyLift)

            context.translateBy(x: center.x, y: center.y + parameters.headBob)
            context.rotate(by: .degrees(parameters.headTilt))
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -150, y: -150)

            drawShadow(in: context)
            drawBody(in: context)
            drawHead(in: context)
            drawCheeks(in: context)
            drawEyes(in: context)
            drawBrows(in: context)
            drawMouth(in: context)
            drawAntenna(in: context)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel("Pomegranate character in \(parameters.state.label) state")
    }

    private func drawShadow(in context: GraphicsContext) {
        context.fill(
            Path(ellipseIn: CGRect(x: 76, y: 248, width: 148, height: 24)),
            with: .color(.black.opacity(0.10))
        )
    }

    private func drawBody(in context: GraphicsContext) {
        let body = Path(roundedRect: CGRect(x: 88, y: 116, width: 124, height: 146), cornerRadius: 58)
        context.fill(body, with: .linearGradient(
            Gradient(colors: [
                Color(red: 0.96, green: 0.30, blue: 0.38),
                Color(red: 0.62, green: 0.05, blue: 0.16)
            ]),
            startPoint: CGPoint(x: 92, y: 116),
            endPoint: CGPoint(x: 205, y: 258)
        ))
        context.stroke(body, with: .color(Color(red: 0.31, green: 0.02, blue: 0.08)), lineWidth: 4)

        var collar = Path()
        collar.move(to: CGPoint(x: 112, y: 132))
        collar.addQuadCurve(to: CGPoint(x: 188, y: 132), control: CGPoint(x: 150, y: 154))
        context.stroke(collar, with: .color(.white.opacity(0.48)), lineWidth: 3)
    }

    private func drawHead(in context: GraphicsContext) {
        let head = Path(ellipseIn: CGRect(x: 70, y: 50, width: 160, height: 136))
        context.fill(head, with: .linearGradient(
            Gradient(colors: [
                Color(red: 1.0, green: 0.55, blue: 0.58),
                Color(red: 0.83, green: 0.13, blue: 0.24)
            ]),
            startPoint: CGPoint(x: 96, y: 56),
            endPoint: CGPoint(x: 218, y: 178)
        ))
        context.stroke(head, with: .color(Color(red: 0.31, green: 0.02, blue: 0.08)), lineWidth: 4)

        let crown = Path { path in
            path.move(to: CGPoint(x: 124, y: 54))
            path.addLine(to: CGPoint(x: 140, y: 28))
            path.addLine(to: CGPoint(x: 153, y: 55))
            path.addLine(to: CGPoint(x: 174, y: 34))
            path.addLine(to: CGPoint(x: 176, y: 66))
        }
        context.stroke(crown, with: .color(Color(red: 0.20, green: 0.30, blue: 0.12)), lineWidth: 8)
        context.stroke(crown, with: .color(Color(red: 0.56, green: 0.75, blue: 0.30)), lineWidth: 4)
    }

    private func drawCheeks(in context: GraphicsContext) {
        let opacity = 0.14 + parameters.cheekWarmth * 0.28
        context.fill(
            Path(ellipseIn: CGRect(x: 90, y: 126, width: 30, height: 18)),
            with: .color(Color(red: 1, green: 0.78, blue: 0.82).opacity(opacity))
        )
        context.fill(
            Path(ellipseIn: CGRect(x: 180, y: 126, width: 30, height: 18)),
            with: .color(Color(red: 1, green: 0.78, blue: 0.82).opacity(opacity))
        )
    }

    private func drawEyes(in context: GraphicsContext) {
        drawEye(in: context, center: CGPoint(x: 118, y: 108))
        drawEye(in: context, center: CGPoint(x: 182, y: 108))
    }

    private func drawEye(in context: GraphicsContext, center: CGPoint) {
        let eyeHeight = max(3, 26 * parameters.eyeOpen * parameters.eyeScale)
        let eyeRect = CGRect(x: center.x - 17, y: center.y - eyeHeight / 2, width: 34, height: eyeHeight)
        context.fill(Path(ellipseIn: eyeRect), with: .color(.white.opacity(0.94)))
        context.stroke(Path(ellipseIn: eyeRect), with: .color(Color(red: 0.24, green: 0.02, blue: 0.07)), lineWidth: 3)

        if eyeHeight > 6 {
            let pupil = CGRect(
                x: center.x - 5 + parameters.gazeX,
                y: center.y - 5 + parameters.gazeY,
                width: 10,
                height: 10
            )
            context.fill(Path(ellipseIn: pupil), with: .color(Color(red: 0.12, green: 0.02, blue: 0.04)))
        }
    }

    private func drawBrows(in context: GraphicsContext) {
        let lift = parameters.browLift
        var left = Path()
        left.move(to: CGPoint(x: 96, y: 82 - lift))
        left.addLine(to: CGPoint(x: 132, y: 78 + parameters.mouthSlant * 18 - lift))
        context.stroke(left, with: .color(Color(red: 0.22, green: 0.02, blue: 0.06)), lineWidth: 4)

        var right = Path()
        right.move(to: CGPoint(x: 168, y: 78 - parameters.mouthSlant * 18 - lift))
        right.addLine(to: CGPoint(x: 204, y: 82 - lift))
        context.stroke(right, with: .color(Color(red: 0.22, green: 0.02, blue: 0.06)), lineWidth: 4)
    }

    private func drawMouth(in context: GraphicsContext) {
        let open = 8 + parameters.mouthOpen * 34
        let width = 26 + parameters.mouthOpen * 20
        let mouthRect = CGRect(x: 150 - width / 2, y: 142 - open / 2, width: width, height: open)

        if parameters.state == .thinking {
            var mouth = Path()
            mouth.move(to: CGPoint(x: 135, y: 145))
            mouth.addQuadCurve(to: CGPoint(x: 166, y: 145), control: CGPoint(x: 149, y: 151 + parameters.mouthOpen * 8))
            context.stroke(mouth, with: .color(Color(red: 0.18, green: 0.01, blue: 0.04)), lineWidth: 4)
        } else {
            context.fill(Path(ellipseIn: mouthRect), with: .color(Color(red: 0.18, green: 0.01, blue: 0.04)))
            context.fill(
                Path(ellipseIn: mouthRect.insetBy(dx: 7, dy: open * 0.56)),
                with: .color(Color(red: 1.0, green: 0.45, blue: 0.54).opacity(0.72))
            )
        }
    }

    private func drawAntenna(in context: GraphicsContext) {
        let wobble = parameters.gazeX * 0.35
        var stem = Path()
        stem.move(to: CGPoint(x: 150, y: 40))
        stem.addQuadCurve(to: CGPoint(x: 154 + wobble, y: 12), control: CGPoint(x: 138 + wobble, y: 24))
        context.stroke(stem, with: .color(Color(red: 0.36, green: 0.48, blue: 0.16)), lineWidth: 4)
        context.fill(
            Path(ellipseIn: CGRect(x: 148 + wobble, y: 6, width: 15, height: 10)),
            with: .color(Color(red: 0.68, green: 0.85, blue: 0.34))
        )
    }
}
