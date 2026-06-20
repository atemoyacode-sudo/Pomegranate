import Foundation
import Observation

struct HesitateSnapshot {
    var state: MotionState
    var confidence: Double
    var awkwardness: Double
    var speechEnergy: Double
    var requestedAt: Date
}

@Observable
final class HesitateCore {
    private(set) var snapshot: HesitateSnapshot

    init(initialState: MotionState = .idle) {
        snapshot = HesitateSnapshot(
            state: initialState,
            confidence: 0.58,
            awkwardness: 0.34,
            speechEnergy: 0.10,
            requestedAt: .now
        )
    }

    func request(_ state: MotionState) {
        snapshot = HesitateSnapshot(
            state: state,
            confidence: confidence(for: state),
            awkwardness: awkwardness(for: state),
            speechEnergy: speechEnergy(for: state),
            requestedAt: .now
        )
    }

    private func confidence(for state: MotionState) -> Double {
        switch state {
        case .idle:
            0.58
        case .thinking:
            0.36
        case .listening:
            0.50
        case .surprised:
            0.18
        }
    }

    private func awkwardness(for state: MotionState) -> Double {
        switch state {
        case .idle:
            0.34
        case .thinking:
            0.72
        case .listening:
            0.48
        case .surprised:
            0.92
        }
    }

    private func speechEnergy(for state: MotionState) -> Double {
        switch state {
        case .idle:
            0.10
        case .thinking:
            0.34
        case .listening:
            0.72
        case .surprised:
            0.68
        }
    }
}
