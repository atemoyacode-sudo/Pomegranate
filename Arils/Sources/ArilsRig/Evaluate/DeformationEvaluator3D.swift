import Foundation
import simd

import ArilsCore

/// Stage-A 3D evaluator. Existing 2D deformation remains authoritative, then
/// v2-only rigid 3D rotations are composed through the parent chain. Keeping
/// the legacy evaluator intact is what preserves old archive appearance.
public struct DeformationEvaluator3D: Sendable {
    private let rig: AvatarRig
    private let legacy: DeformationEvaluator
    private let defaults: [ParameterID: Float]
    private let partsByID: [String: AvatarPart]

    public init(rig: AvatarRig) {
        self.rig = rig
        self.legacy = DeformationEvaluator(rig: rig)
        self.defaults = Dictionary(rig.parameters.map { ($0.id, $0.defaultValue) }, uniquingKeysWith: { first, _ in first })
        self.partsByID = Dictionary(rig.parts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public func evaluate(parameters: [ParameterID: Float]) -> [String: [SIMD3<Float>]] {
        let planar = legacy.evaluate(parameters: parameters)
        var result: [String: [SIMD3<Float>]] = [:]
        for part in rig.parts {
            guard let xy = planar[part.id], xy.count == part.mesh.vertexCount else { continue }
            var vertices = zip(xy, part.mesh.depths).map { SIMD3($0.0.x, $0.0.y, $0.1) }
            for owner in ancestry(of: part) {
                for operation in owner.deformations {
                    guard case let .rotate3D(parameter, axis, pivot, degreesPerUnit) = operation else { continue }
                    let deviation = (parameters[parameter] ?? defaults[parameter] ?? 0) - (defaults[parameter] ?? 0)
                    guard deviation != 0 else { continue }
                    let localPivot = transformedPivot(
                        owner: owner,
                        normalizedPivot: pivot,
                        planar: planar
                    )
                    let rotation = Self.rotation(axis: axis, radians: deviation * degreesPerUnit * .pi / 180)
                    vertices = vertices.map { localPivot + rotation * ($0 - localPivot) }
                }
            }
            result[part.id] = vertices
        }
        return result
    }

    private func transformedPivot(
        owner: AvatarPart,
        normalizedPivot: SIMD3<Float>,
        planar: [String: [SIMD2<Float>]]
    ) -> SIMD3<Float> {
        let restPoint = SIMD2(
            Float(owner.rect.minX) + normalizedPivot.x * Float(owner.rect.width),
            Float(owner.rect.minY) + normalizedPivot.y * Float(owner.rect.height)
        )
        guard let evaluated = planar[owner.id], !owner.mesh.vertices.isEmpty else {
            return SIMD3(restPoint.x, restPoint.y, normalizedPivot.z)
        }
        let index = owner.mesh.vertices.indices.min { left, right in
            simd_distance_squared(owner.mesh.vertices[left], restPoint)
                < simd_distance_squared(owner.mesh.vertices[right], restPoint)
        } ?? 0
        guard index < evaluated.count, index < owner.mesh.depths.count else {
            return SIMD3(restPoint.x, restPoint.y, normalizedPivot.z)
        }
        return SIMD3(evaluated[index].x, evaluated[index].y, owner.mesh.depths[index] + normalizedPivot.z)
    }

    private func ancestry(of part: AvatarPart) -> [AvatarPart] {
        var chain = [part]
        var cursor = part
        var visited = Set([part.id])
        while let parentID = cursor.parentID,
              let parent = partsByID[parentID],
              visited.insert(parent.id).inserted {
            chain.append(parent)
            cursor = parent
        }
        return chain.reversed()
    }

    private static func rotation(axis: Rotation3DAxis, radians: Float) -> simd_float3x3 {
        let c = cos(radians), s = sin(radians)
        switch axis {
        case .x:
            return simd_float3x3(columns: (SIMD3(1, 0, 0), SIMD3(0, c, s), SIMD3(0, -s, c)))
        case .y:
            return simd_float3x3(columns: (SIMD3(c, 0, -s), SIMD3(0, 1, 0), SIMD3(s, 0, c)))
        case .z:
            return simd_float3x3(columns: (SIMD3(c, s, 0), SIMD3(-s, c, 0), SIMD3(0, 0, 1)))
        }
    }
}
