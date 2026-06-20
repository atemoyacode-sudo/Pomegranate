import Foundation

struct TrilobiteInputSnapshot {
    var cameraEnabled: Bool
    var microphoneEnabled: Bool
    var cameraPermission: TrilobitePermissionState
    var microphonePermission: TrilobitePermissionState
    var audioLevel: Double
    var faceDetected: Bool
    var faceBoundingBox: CGRect?
    var gazeX: Double
    var gazeY: Double
    var faceArea: Double
    var updatedAt: Date

    var isListening: Bool {
        microphoneEnabled && audioLevel > 0.18
    }

    var faceIsClose: Bool {
        faceDetected && faceArea > 0.22
    }

    static let inactive = TrilobiteInputSnapshot(
        cameraEnabled: false,
        microphoneEnabled: false,
        cameraPermission: .notDetermined,
        microphonePermission: .notDetermined,
        audioLevel: 0,
        faceDetected: false,
        faceBoundingBox: nil,
        gazeX: 0,
        gazeY: 0,
        faceArea: 0,
        updatedAt: .now
    )
}

enum TrilobitePermissionState: String {
    case notDetermined
    case granted
    case denied

    var label: String {
        switch self {
        case .notDetermined:
            "not determined"
        case .granted:
            "granted"
        case .denied:
            "denied"
        }
    }
}
