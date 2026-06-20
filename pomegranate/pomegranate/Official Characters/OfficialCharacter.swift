import SwiftUI

enum OfficialCharacterExpression: String, CaseIterable, Codable, Identifiable {
    case neutral
    case happy
    case awkward
    case thinking
    case surprised

    var id: String { rawValue }

    var label: String {
        switch self {
        case .neutral:
            "neutral"
        case .happy:
            "happy"
        case .awkward:
            "awkward"
        case .thinking:
            "thinking"
        case .surprised:
            "surprised"
        }
    }
}

struct OfficialCharacter: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var note: String
    var presentation: OfficialCharacterPresentation
    var assetName: String?
    var bodyColor: RGBAColor
    var hairColor: RGBAColor
    var accentColor: RGBAColor
    var skinColor: RGBAColor
    var eyeColor: RGBAColor
    var motionProfile: OfficialMotionProfile
}

enum OfficialCharacterPresentation: String, CaseIterable, Codable, Identifiable {
    case feminine
    case masculine

    var id: String { rawValue }

    var label: String {
        switch self {
        case .feminine:
            "feminine"
        case .masculine:
            "masculine"
        }
    }
}

struct OfficialMotionProfile: Codable, Equatable {
    var bounce: Double
    var headLag: Double
    var gazeRange: Double
    var mouthRange: Double
}

struct OfficialFaceOverlayProfile: Equatable {
    var leftEye: CGPoint
    var rightEye: CGPoint
    var eyeSize: CGSize
    var mouth: CGPoint
    var mouthSize: CGSize
}

struct RGBAColor: Codable, Equatable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double

    init(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    var color: Color {
        Color(red: red, green: green, blue: blue, opacity: alpha)
    }
}

enum OfficialCharacterCatalog {
    static let characters: [OfficialCharacter] = [
        OfficialCharacter(
            id: "pome-default",
            name: "Pome",
            note: "shy hoodie companion",
            presentation: .feminine,
            assetName: "OfficialPome",
            bodyColor: RGBAColor(0.96, 0.91, 0.84),
            hairColor: RGBAColor(0.18, 0.17, 0.19),
            accentColor: RGBAColor(0.90, 0.20, 0.32),
            skinColor: RGBAColor(1.0, 0.78, 0.69),
            eyeColor: RGBAColor(0.20, 0.34, 0.42),
            motionProfile: OfficialMotionProfile(bounce: 1.0, headLag: 0.9, gazeRange: 1.0, mouthRange: 1.0)
        ),
        OfficialCharacter(
            id: "pome-mint",
            name: "Aoi",
            note: "calm sweatshirt companion",
            presentation: .masculine,
            assetName: "OfficialAoi",
            bodyColor: RGBAColor(0.50, 0.56, 0.64),
            hairColor: RGBAColor(0.16, 0.15, 0.16),
            accentColor: RGBAColor(0.32, 0.46, 0.62),
            skinColor: RGBAColor(0.98, 0.77, 0.68),
            eyeColor: RGBAColor(0.24, 0.32, 0.42),
            motionProfile: OfficialMotionProfile(bounce: 0.72, headLag: 1.2, gazeRange: 1.16, mouthRange: 0.86)
        ),
        OfficialCharacter(
            id: "pome-night",
            name: "Mika",
            note: "bright sporty companion",
            presentation: .feminine,
            assetName: "OfficialMika",
            bodyColor: RGBAColor(0.88, 0.92, 0.84),
            hairColor: RGBAColor(0.47, 0.32, 0.27),
            accentColor: RGBAColor(0.36, 0.58, 0.45),
            skinColor: RGBAColor(0.96, 0.74, 0.68),
            eyeColor: RGBAColor(0.45, 0.27, 0.19),
            motionProfile: OfficialMotionProfile(bounce: 1.28, headLag: 0.72, gazeRange: 1.25, mouthRange: 1.16)
        ),
        OfficialCharacter(
            id: "pome-soda",
            name: "Haru",
            note: "quiet cardigan companion",
            presentation: .masculine,
            assetName: "OfficialHaru",
            bodyColor: RGBAColor(0.86, 0.76, 0.66),
            hairColor: RGBAColor(0.54, 0.43, 0.34),
            accentColor: RGBAColor(0.62, 0.45, 0.32),
            skinColor: RGBAColor(1.0, 0.78, 0.66),
            eyeColor: RGBAColor(0.34, 0.30, 0.25),
            motionProfile: OfficialMotionProfile(bounce: 0.48, headLag: 1.45, gazeRange: 0.78, mouthRange: 0.72)
        )
    ]

    static func exactCharacter(id: String?) -> OfficialCharacter? {
        guard let id else {
            return nil
        }
        return characters.first(where: { $0.id == id })
    }

    static func character(id: String?) -> OfficialCharacter {
        exactCharacter(id: id) ?? characters[0]
    }
}

extension OfficialCharacter {
    var faceOverlayProfile: OfficialFaceOverlayProfile {
        // Coordinates are normalized against the full 390x900 official PNG canvas.
        // Keep these per-character: the heads are not centered identically in the artwork.
        switch assetName {
        case "OfficialPome":
            OfficialFaceOverlayProfile(
                leftEye: CGPoint(x: 0.461, y: 0.302),
                rightEye: CGPoint(x: 0.635, y: 0.300),
                eyeSize: CGSize(width: 0.078, height: 0.040),
                mouth: CGPoint(x: 0.505, y: 0.347),
                mouthSize: CGSize(width: 0.030, height: 0.007)
            )
        case "OfficialAoi":
            OfficialFaceOverlayProfile(
                leftEye: CGPoint(x: 0.398, y: 0.251),
                rightEye: CGPoint(x: 0.588, y: 0.251),
                eyeSize: CGSize(width: 0.086, height: 0.041),
                mouth: CGPoint(x: 0.501, y: 0.291),
                mouthSize: CGSize(width: 0.035, height: 0.007)
            )
        case "OfficialMika":
            OfficialFaceOverlayProfile(
                leftEye: CGPoint(x: 0.386, y: 0.260),
                rightEye: CGPoint(x: 0.575, y: 0.259),
                eyeSize: CGSize(width: 0.086, height: 0.046),
                mouth: CGPoint(x: 0.502, y: 0.304),
                mouthSize: CGSize(width: 0.090, height: 0.025)
            )
        case "OfficialHaru":
            OfficialFaceOverlayProfile(
                leftEye: CGPoint(x: 0.327, y: 0.260),
                rightEye: CGPoint(x: 0.505, y: 0.259),
                eyeSize: CGSize(width: 0.082, height: 0.039),
                mouth: CGPoint(x: 0.444, y: 0.302),
                mouthSize: CGSize(width: 0.030, height: 0.007)
            )
        default:
            OfficialFaceOverlayProfile(
                leftEye: CGPoint(x: 0.405, y: 0.282),
                rightEye: CGPoint(x: 0.595, y: 0.282),
                eyeSize: CGSize(width: 0.080, height: 0.036),
                mouth: CGPoint(x: 0.500, y: 0.330),
                mouthSize: CGSize(width: 0.040, height: 0.008)
            )
        }
    }

    var rigDocument: RigDocument {
        RigDocument(
            version: 1,
            imageName: assetName,
            imageSize: CGSize(width: 390, height: 900),
            parts: [
                RigPart(
                    kind: .body,
                    normalizedRect: CGRect(x: 0.09, y: 0.31, width: 0.82, height: 0.635),
                    shape: .rectangle,
                    anchorPoint: CGPoint(x: 0.5, y: 0.20),
                    zIndex: 0
                ),
                RigPart(
                    kind: .head,
                    normalizedRect: CGRect(x: 0.08, y: 0.02, width: 0.84, height: 0.36),
                    shape: .rectangle,
                    anchorPoint: CGPoint(x: 0.5, y: 0.72),
                    zIndex: 10
                ),
                RigPart(
                    kind: .hair,
                    normalizedRect: CGRect(x: 0.08, y: 0.02, width: 0.84, height: 0.22),
                    shape: .rectangle,
                    anchorPoint: CGPoint(x: 0.5, y: 0.76),
                    zIndex: 20
                ),
                RigPart(
                    kind: .leftEye,
                    normalizedRect: CGRect(x: 0.355, y: 0.255, width: 0.105, height: 0.055),
                    shape: .ellipse,
                    anchorPoint: CGPoint(x: 0.5, y: 0.5),
                    zIndex: 30
                ),
                RigPart(
                    kind: .rightEye,
                    normalizedRect: CGRect(x: 0.54, y: 0.255, width: 0.105, height: 0.055),
                    shape: .ellipse,
                    anchorPoint: CGPoint(x: 0.5, y: 0.5),
                    zIndex: 30
                ),
                RigPart(
                    kind: .mouth,
                    normalizedRect: CGRect(x: 0.47, y: 0.315, width: 0.06, height: 0.022),
                    shape: .ellipse,
                    anchorPoint: CGPoint(x: 0.5, y: 0.5),
                    zIndex: 35
                )
            ]
        )
    }
}
