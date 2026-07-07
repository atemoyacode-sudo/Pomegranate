import CoreGraphics
import Foundation
import simd
import Testing

import ArilsCore
@testable import ArilsRig

private func makeRig(parts: [AvatarPart]) -> AvatarRig {
    AvatarRig(
        imageWidth: 200,
        imageHeight: 200,
        parts: parts,
        parameters: StandardParameters.all
    )
}

private func part(
    id: String,
    parentID: String? = nil,
    rect: CGRect = CGRect(x: 50, y: 50, width: 100, height: 100),
    pivot: SIMD2<Float> = SIMD2(0.5, 0.5),
    deformations: [DeformationOp]
) -> AvatarPart {
    AvatarPart(
        id: id,
        kind: .body,
        parentID: parentID,
        rect: rect,
        pivot: pivot,
        zOrder: 0,
        mesh: .grid(rect: rect, columns: 2, rows: 2),
        deformations: deformations
    )
}

@Test func translateMovesByGainTimesDeviation() {
    let rig = makeRig(parts: [
        part(id: "a", deformations: [.translate(parameter: .bodyAngleX, gainX: 0.01, gainY: 0)])
    ])
    let evaluator = DeformationEvaluator(rig: rig)
    let rest = evaluator.evaluate(parameters: [:])["a"]!
    let moved = evaluator.evaluate(parameters: [.bodyAngleX: 10])["a"]!
    for (before, after) in zip(rest, moved) {
        #expect(abs((after.x - before.x) - 0.01 * 100 * 10) < 0.001)
        #expect(abs(after.y - before.y) < 0.001)
    }
}

@Test func rotationIsRigidAroundPivot() {
    let rig = makeRig(parts: [
        part(id: "a", deformations: [.rotate(parameter: .angleZ, pivot: SIMD2(0.5, 1.0), degreesPerUnit: 1)])
    ])
    let evaluator = DeformationEvaluator(rig: rig)
    let pivot = SIMD2<Float>(100, 150)
    let rest = evaluator.evaluate(parameters: [:])["a"]!
    let rotated = evaluator.evaluate(parameters: [.angleZ: 20])["a"]!
    for (before, after) in zip(rest, rotated) {
        #expect(abs(simd_distance(before, pivot) - simd_distance(after, pivot)) < 0.01)
    }
    // Something actually moved.
    #expect(simd_distance(rest[0], rotated[0]) > 1)
}

@Test func scaleUsesDeviationFromDefault() {
    // eyeLeftOpen has default 1: at value 1 nothing moves, at 0 it collapses.
    let rig = makeRig(parts: [
        part(id: "eye", deformations: [.scale(parameter: .eyeLeftOpen, pivot: SIMD2(0.5, 0.5), gainX: 0, gainY: 0.92)])
    ])
    let evaluator = DeformationEvaluator(rig: rig)
    let atDefault = evaluator.evaluate(parameters: [.eyeLeftOpen: 1])["eye"]!
    let rest = evaluator.evaluate(parameters: [:])["eye"]!
    for (a, b) in zip(atDefault, rest) {
        #expect(simd_distance(a, b) < 0.001)
    }

    let closed = evaluator.evaluate(parameters: [.eyeLeftOpen: 0])["eye"]!
    func height(_ vertices: [SIMD2<Float>]) -> Float {
        vertices.map(\.y).max()! - vertices.map(\.y).min()!
    }
    #expect(abs(height(closed) / height(rest) - 0.08) < 0.001)
}

@Test func childInheritsParentAffineMotion() {
    let rig = makeRig(parts: [
        part(id: "parent", deformations: [.translate(parameter: .bodyY, gainX: 0, gainY: -0.012)]),
        part(
            id: "child",
            parentID: "parent",
            rect: CGRect(x: 70, y: 60, width: 20, height: 20),
            deformations: []
        ),
    ])
    let evaluator = DeformationEvaluator(rig: rig)
    let rest = evaluator.evaluate(parameters: [:])["child"]!
    let lifted = evaluator.evaluate(parameters: [.bodyY: 1])["child"]!
    for (before, after) in zip(rest, lifted) {
        #expect(abs((after.y - before.y) - (-0.012 * 100)) < 0.001)
    }
}

@Test func perspectiveShiftMovesCenterNotEdges() {
    let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
    let rig = makeRig(parts: [
        AvatarPart(
            id: "head", kind: .head, rect: rect, pivot: SIMD2(0.5, 1),
            zOrder: 0, mesh: .grid(rect: rect, columns: 4, rows: 4),
            deformations: [.perspectiveShift(parameterX: .angleX, parameterY: .angleY, strength: 0.06)]
        )
    ])
    let evaluator = DeformationEvaluator(rig: rig)
    let rest = evaluator.evaluate(parameters: [:])["head"]!
    let turned = evaluator.evaluate(parameters: [.angleX: 30])["head"]!

    // Corner vertex (0,0) must not move; center vertex moves right.
    #expect(simd_distance(rest[0], turned[0]) < 0.001)
    let centerIndex = 2 * 5 + 2 // row 2, column 2 of a 5x5 vertex grid
    #expect(turned[centerIndex].x - rest[centerIndex].x > 4)
}

@Test func regionSwayIsNotInheritedByChildren() {
    let parentRect = CGRect(x: 0, y: 0, width: 100, height: 100)
    let rig = makeRig(parts: [
        AvatarPart(
            id: "head", kind: .head, rect: parentRect, pivot: SIMD2(0.5, 1),
            zOrder: 0, mesh: .grid(rect: parentRect, columns: 2, rows: 2),
            deformations: [
                .regionSway(
                    parameter: .hairFrontSway,
                    region: CGRect(x: 0, y: 0, width: 1, height: 1),
                    axis: .horizontal, profile: .bell, gain: 0.05
                )
            ]
        ),
        // Child pivot sits mid-region where sway weight is maximal.
        part(
            id: "eye",
            parentID: "head",
            rect: CGRect(x: 40, y: 40, width: 20, height: 20),
            deformations: []
        ),
    ])
    let evaluator = DeformationEvaluator(rig: rig)
    let rest = evaluator.evaluate(parameters: [:])
    let swaying = evaluator.evaluate(parameters: [.hairFrontSway: 1])

    // The head's own mid vertices sway...
    #expect(simd_distance(rest["head"]![4], swaying["head"]![4]) > 0.5)
    // ...but the child does not move at all.
    for (before, after) in zip(rest["eye"]!, swaying["eye"]!) {
        #expect(simd_distance(before, after) < 0.001)
    }
}

@Test func evaluationIsPure() {
    let rig = BindingSynthesizer.makeRig(plan: PartPlanner.plan(
        layout: FaceLayout(
            headRect: CGRect(x: 45, y: 15, width: 110, height: 110),
            eyeLeftRect: CGRect(x: 63, y: 77, width: 24, height: 16),
            eyeRightRect: CGRect(x: 113, y: 77, width: 24, height: 16),
            mouthRect: CGRect(x: 90, y: 111, width: 20, height: 8),
            confidence: 1
        ),
        subjectMask: FloatPlane(width: 4, height: 4, fill: 1),
        imageWidth: 200,
        imageHeight: 260
    ))
    let evaluator = DeformationEvaluator(rig: rig)
    let parameters: [ParameterID: Float] = [.angleX: 12, .angleZ: -6, .breath: 0.7, .hairFrontSway: 0.4]
    let first = evaluator.evaluate(parameters: parameters)
    let second = evaluator.evaluate(parameters: parameters)
    for (partID, vertices) in first {
        for (a, b) in zip(vertices, second[partID]!) {
            #expect(a == b)
        }
    }
}
