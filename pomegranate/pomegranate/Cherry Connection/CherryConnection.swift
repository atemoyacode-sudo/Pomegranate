import Foundation

struct CherryConnection {
    func parameters(from snapshot: HesitateSnapshot, at date: Date) -> MotionParameters {
        parameters(from: snapshot, trilobite: .inactive, at: date)
    }

    func parameters(from snapshot: HesitateSnapshot, trilobite: TrilobiteInputSnapshot, at date: Date) -> MotionParameters {
        let time = date.timeIntervalSinceReferenceDate
        let age = max(0, date.timeIntervalSince(snapshot.requestedAt))
        let lag = hesitantLag(age: age, awkwardness: snapshot.awkwardness)
        let effectiveState = effectiveState(coreState: snapshot.state, trilobite: trilobite)
        let inputEnergy = max(snapshot.speechEnergy, trilobite.audioLevel)
        let inputAwkwardness = min(1, snapshot.awkwardness + trilobite.audioLevel * 0.18)
        let blink = blinkAmount(time: time, awkwardness: snapshot.awkwardness)
        let breathing = sin(time * 2.1) * (5 + inputAwkwardness * 3)
        let tinyMistake = sin(time * 11.0) * inputAwkwardness

        var parameters = baseParameters(for: effectiveState)
        parameters.bodyLift = breathing * lag
        parameters.headBob = (sin(time * 1.4 + 0.7) * 2.4 + tinyMistake) * lag
        parameters.headTilt *= lag
        parameters.eyeOpen = max(0.05, parameters.eyeOpen - blink)
        parameters.gazeX = gazeX(time: time, state: effectiveState, trilobite: trilobite) * lag
        parameters.gazeY = gazeY(time: time, state: effectiveState, trilobite: trilobite) * lag
        parameters.mouthOpen = mouthOpen(time: time, energy: inputEnergy, state: effectiveState) * lag
        parameters.cheekWarmth = min(1, parameters.cheekWarmth + inputAwkwardness * 0.18)
        return parameters
    }

    private func effectiveState(coreState: MotionState, trilobite: TrilobiteInputSnapshot) -> MotionState {
        if trilobite.faceIsClose {
            return .surprised
        }

        if trilobite.isListening {
            return .listening
        }

        return coreState
    }

    private func baseParameters(for state: MotionState) -> MotionParameters {
        switch state {
        case .idle:
            var parameters = MotionParameters.neutral
            parameters.state = .idle
            parameters.headTilt = -2
            parameters.eyeScale = 1
            parameters.browLift = 0
            parameters.mouthSlant = 0.04
            return parameters
        case .thinking:
            var parameters = MotionParameters.neutral
            parameters.state = .thinking
            parameters.headTilt = 8
            parameters.eyeScale = 0.88
            parameters.browLift = -4
            parameters.mouthSlant = -0.12
            parameters.cheekWarmth = 0.42
            return parameters
        case .listening:
            var parameters = MotionParameters.neutral
            parameters.state = .listening
            parameters.headTilt = 3
            parameters.eyeOpen = 1.05
            parameters.eyeScale = 1.04
            parameters.browLift = 3
            parameters.mouthSlant = 0.08
            parameters.cheekWarmth = 0.52
            return parameters
        case .surprised:
            var parameters = MotionParameters.neutral
            parameters.state = .surprised
            parameters.headTilt = -7
            parameters.eyeOpen = 1.2
            parameters.eyeScale = 1.18
            parameters.browLift = 10
            parameters.mouthSlant = 0.16
            parameters.cheekWarmth = 0.62
            return parameters
        }
    }

    private func hesitantLag(age: TimeInterval, awkwardness: Double) -> Double {
        let delay = 0.10 + awkwardness * 0.36
        let delayedAge = max(0, age - delay)
        return 1 - exp(-delayedAge * 3.8)
    }

    private func blinkAmount(time: TimeInterval, awkwardness: Double) -> Double {
        let interval = 3.2 - awkwardness * 0.8
        let phase = time.truncatingRemainder(dividingBy: interval)
        let primaryBlink = exp(-pow((phase - 0.10) / 0.055, 2))
        let nervousBlink = awkwardness > 0.65 ? exp(-pow((phase - 0.42) / 0.05, 2)) * 0.62 : 0
        return min(0.95, primaryBlink + nervousBlink)
    }

    private func gazeX(time: TimeInterval, state: MotionState, trilobite: TrilobiteInputSnapshot) -> Double {
        if trilobite.faceDetected {
            return trilobite.gazeX
        }

        switch state {
        case .idle:
            return sin(time * 0.72) * 6
        case .thinking:
            return -10 + sin(time * 1.9) * 4
        case .listening:
            return sin(time * 2.7) * (4 + trilobite.audioLevel * 7)
        case .surprised:
            return sin(time * 8.0) * 2
        }
    }

    private func gazeY(time: TimeInterval, state: MotionState, trilobite: TrilobiteInputSnapshot) -> Double {
        if trilobite.faceDetected {
            return trilobite.gazeY
        }

        switch state {
        case .idle:
            return sin(time * 0.53 + 1.2) * 3
        case .thinking:
            return 5 + sin(time * 1.2) * 2
        case .listening:
            return -1 + sin(time * 3.6) * (2 + trilobite.audioLevel * 4)
        case .surprised:
            return -4 + sin(time * 7.0) * 1.5
        }
    }

    private func mouthOpen(time: TimeInterval, energy: Double, state: MotionState) -> Double {
        let chatter = abs(sin(time * 9.2) * cos(time * 4.7))
        let base: Double
        switch state {
        case .idle:
            base = 0.05
        case .thinking:
            base = 0.10
        case .listening:
            base = 0.12
        case .surprised:
            base = 0.45
        }
        return min(1, base + chatter * energy)
    }
}
