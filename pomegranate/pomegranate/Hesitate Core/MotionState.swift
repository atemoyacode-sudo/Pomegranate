import Foundation

enum MotionState: String, CaseIterable, Identifiable {
    case idle
    case thinking
    case listening
    case surprised

    var id: String { rawValue }

    var label: String {
        switch self {
        case .idle:
            "idle"
        case .thinking:
            "thinking"
        case .listening:
            "listening"
        case .surprised:
            "surprised"
        }
    }
}
