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
    var faceYawDegrees: Double
    var facePitchDegrees: Double
    var faceRollDegrees: Double
    var leftEyeAspectRatio: Double
    var rightEyeAspectRatio: Double
    var mouthAspectRatio: Double
    var faceTrackingConfidence: Double
    var faceLandmarksAvailable: Bool
    /// Exponentially smoothed wall-clock cost of the local Vision request.
    var faceAnalysisDurationMilliseconds: Double
    var updatedAt: Date

    var isListening: Bool {
        microphoneEnabled && audioLevel > 0.18
    }

    var faceIsClose: Bool {
        faceDetected && faceArea > 0.22
    }

    /// The request is scheduled at 7 Hz; this reports whether its measured
    /// wall-clock cost still fits inside one scheduling interval.
    var faceAnalysisFitsSevenHertzBudget: Bool {
        faceAnalysisDurationMilliseconds == 0
            || faceAnalysisDurationMilliseconds <= 1_000 / TrilobiteFaceMetrics.targetAnalysisHertz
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
        faceYawDegrees: 0,
        facePitchDegrees: 0,
        faceRollDegrees: 0,
        leftEyeAspectRatio: 0,
        rightEyeAspectRatio: 0,
        mouthAspectRatio: 0,
        faceTrackingConfidence: 0,
        faceLandmarksAvailable: false,
        faceAnalysisDurationMilliseconds: 0,
        updatedAt: .now
    )
}

enum TrilobiteFaceMetrics {
    static let targetAnalysisHertz = 7.0

    /// Landmark contour bounding-height / bounding-width. This is invariant
    /// to the face observation's image-space scale and is shared by eyes and
    /// outer lips.
    static func aspectRatio(points: [CGPoint]) -> Double {
        guard points.count >= 2 else {
            return 0
        }
        let xs = points.map(\.x)
        let ys = points.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(),
              let minY = ys.min(), let maxY = ys.max() else {
            return 0
        }
        let width = maxX - minX
        let height = maxY - minY
        guard width > 0, width.isFinite, height.isFinite else {
            return 0
        }
        return max(0, Double(height / width))
    }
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
