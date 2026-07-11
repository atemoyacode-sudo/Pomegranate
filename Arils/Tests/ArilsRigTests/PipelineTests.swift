import CoreGraphics
import Foundation
import simd
import Testing

import ArilsCore

@Test func sideMaskProducesNormalizedThicknessByRow() {
    var mask = FloatPlane(width: 10, height: 3)
    for x in 2...7 { mask[x, 1] = 1 }
    let profile = ThicknessProfile.fromSideMask(mask)
    #expect(profile.rows == [0, 0.6, 0])
    #expect(abs(profile.sample(v: 0.5) - 0.6) < 0.001)
}

@Test func thicknessProfileAlignmentMapsRegisteredNecksToTheSameRow() {
    let profile = ThicknessProfile(rows: [0, 0.25, 0.5, 0.75, 1])
    let registration = QualityViewRegistration(
        frontNeck: SIMD2(0.5, 0.5),
        sideNeck: SIMD2(0.5, 0.75),
        sideScale: 1
    )
    let aligned = profile.alignedToFront(
        rowCount: 5,
        frontImageHeight: 100,
        sideImageHeight: 100,
        registration: registration
    )
    #expect(abs(aligned.rows[2] - 0.75) < 0.001)
}

@Test func silhouetteDepthIsZeroOutsideAndRisesSymmetricallyInward() {
    var front = FloatPlane(width: 9, height: 3)
    for x in 1...7 { front[x, 1] = 1 }
    let depth = SilhouetteDepthEstimator(defaultThickness: 0.4).estimate(frontMask: front, sideThickness: nil)
    #expect(depth[0, 1] == 0)
    #expect(depth[1, 1] == 0)
    #expect(depth[4, 1] > depth[3, 1])
    #expect(abs(depth[2, 1] - depth[6, 1]) < 0.0001)
    #expect(abs(depth[3, 1] - depth[5, 1]) < 0.0001)
}

@Test func depthMapRoundTripsAndProducesDebugDump() throws {
    var map = DepthMap(width: 2, height: 2)
    map[1, 1] = 0.5
    let restored = try JSONDecoder().decode(DepthMap.self, from: JSONEncoder().encode(map))
    #expect(restored == map)
    #expect(String(decoding: map.debugPGMData().prefix(2), as: UTF8.self) == "P5")
}
@testable import ArilsRig

// MARK: - Bitmap & planes

@Test func bitmapRoundTripsPixels() {
    var bitmap = Bitmap(width: 4, height: 4)
    bitmap.setRGBA(x: 1, y: 2, SIMD4(0.5, 0.25, 1, 1))
    let read = bitmap.rgba(x: 1, y: 2)
    #expect(abs(read.x - 0.5) < 0.01)
    #expect(abs(read.z - 1) < 0.01)
    #expect(bitmap.rgba(x: -1, y: 0) == .zero)
}

@Test func bitmapDownscaleHalvesDimensions() {
    let bitmap = Bitmap(width: 100, height: 50)
    let small = bitmap.downscaled(maxDimension: 50)
    #expect(small.width == 50)
    #expect(small.height == 25)
}

@Test func bitmapCropClamps() {
    let bitmap = SyntheticCharacter.bitmap()
    let crop = bitmap.cropped(to: CGRect(x: -10, y: -10, width: 60, height: 60))
    #expect(crop.width == 50)
    #expect(crop.height == 50)
}

@Test func cgImageRoundTripPreservesSize() {
    let bitmap = SyntheticCharacter.bitmap()
    let image = bitmap.cgImage()!
    let reloaded = Bitmap(image: image)!
    #expect(reloaded.width == bitmap.width)
    #expect(reloaded.height == bitmap.height)
    // A known interior pixel survives.
    let skin = reloaded.rgba(x: 100, y: 60)
    #expect(skin.w > 0.9)
    #expect(skin.x > 0.8)
}

@Test func floatPlaneBilinearSampling() {
    var plane = FloatPlane(width: 2, height: 2)
    plane[1, 0] = 1
    plane[1, 1] = 1
    #expect(abs(plane.sample(u: 0.5, v: 0.5) - 0.5) < 0.001)
    #expect(abs(plane.sample(u: 1, v: 1) - 1) < 0.001)
}

@Test func gradientDetectsEdges() {
    var plane = FloatPlane(width: 10, height: 10)
    for y in 0..<10 {
        for x in 5..<10 {
            plane[x, y] = 1
        }
    }
    let gradient = plane.gradientMagnitude()
    #expect(gradient[5, 5] > 0.3)
    #expect(gradient[1, 5] < 0.01)
}

// MARK: - Hole filling

@Test func holeFillerHealsWithSurroundingColor() {
    var bitmap = Bitmap(width: 40, height: 40)
    let red = SIMD4<Float>(0.8, 0.2, 0.1, 1)
    for y in 0..<40 {
        for x in 0..<40 {
            bitmap.setRGBA(x: x, y: y, red)
        }
    }
    // Punch a transparent hole and heal it.
    for y in 15..<25 {
        for x in 15..<25 {
            bitmap.setRGBA(x: x, y: y, .zero)
        }
    }
    HoleFiller.fillHole(in: &bitmap, region: CGRect(x: 5, y: 5, width: 30, height: 30)) { x, y in
        (10..<20).contains(x) && (10..<20).contains(y)
    }
    let healed = bitmap.rgba(x: 19, y: 19)
    #expect(healed.w > 0.9)
    #expect(abs(healed.x - red.x) < 0.1)
}

// MARK: - Face estimation

@Test func animeEstimatorFindsSyntheticFace() async {
    let bitmap = SyntheticCharacter.bitmap()
    let context = AnalysisContext(originalImage: bitmap.cgImage()!, analysis: bitmap)
    let mask = await AlphaSubjectMaskProvider().mask(for: context)
    #expect(mask != nil)
    guard let mask else { return }

    let layout = await AnimeFaceEstimator().estimateLayout(context: context, subjectMask: mask)
    #expect(layout != nil)
    guard let layout else { return }

    // Head covers the drawn circle.
    #expect(layout.headRect.minY < 30)
    #expect(layout.headRect.maxY > 100)

    // Eyes near their true centers (generous tolerance for the heuristic).
    let eyeLeft = SIMD2(Float(layout.eyeLeftRect.midX), Float(layout.eyeLeftRect.midY))
    let eyeRight = SIMD2(Float(layout.eyeRightRect.midX), Float(layout.eyeRightRect.midY))
    #expect(simd_distance(eyeLeft, SyntheticCharacter.eyeLeftCenter) < 20)
    #expect(simd_distance(eyeRight, SyntheticCharacter.eyeRightCenter) < 20)

    // Mouth near its true center.
    let mouth = SIMD2(Float(layout.mouthRect.midX), Float(layout.mouthRect.midY))
    #expect(simd_distance(mouth, SyntheticCharacter.mouthCenter) < 22)

    #expect(layout.confidence > 0.2)
}

@Test func alphaMaskProviderRejectsOpaqueImages() async {
    var opaque = Bitmap(width: 32, height: 32)
    for y in 0..<32 {
        for x in 0..<32 {
            opaque.setRGBA(x: x, y: y, SIMD4(0.5, 0.5, 0.5, 1))
        }
    }
    let context = AnalysisContext(originalImage: opaque.cgImage()!, analysis: opaque)
    let mask = await AlphaSubjectMaskProvider().mask(for: context)
    #expect(mask == nil)
}

@Test func disconnectedSubjectCandidatesCanBeIsolated() {
    var mask = FloatPlane(width: 40, height: 24)
    for y in 3..<21 {
        for x in 3..<15 { mask[x, y] = 1 }
        for x in 25..<37 { mask[x, y] = 1 }
    }

    let candidates = SubjectCandidates.candidates(in: mask)
    #expect(candidates.count == 2)
    #expect(candidates[0].normalizedBounds.midX < 0.5)
    #expect(candidates[1].normalizedBounds.midX > 0.5)
    #expect(candidates.allSatisfy { $0.normalizedBounds.maxX <= 1 && $0.normalizedBounds.maxY <= 1 })

    let selected = SubjectCandidates.mask(in: mask, selecting: candidates[1].id)
    #expect(selected != nil)
    guard let selected else { return }
    #expect(selected[8, 12] == 0)   // unselected left person becomes transparent
    #expect(selected[30, 12] == 1)  // selected right person remains
}

@Test func qualityPairAssessmentKeepsUncertaintyAndNamesSuspectFile() async throws {
    let pipeline = AutoRigPipeline()
    let same = try await pipeline.assessQualityPair(
        front: SyntheticCharacter.cgImage(),
        side: SyntheticCharacter.cgImage(),
        sideFileName: "same-character-side.png"
    )
    #expect(same.sameCharacterConfidence > 0.9)
    #expect(!same.warnings.contains {
        if case .possibleDifferentCharacter = $0 { return true }
        return false
    })

    var unrelated = SyntheticCharacter.bitmap()
    for y in 0..<unrelated.height {
        for x in 0..<unrelated.width where unrelated.alpha(x: x, y: y) > 0.5 {
            unrelated.setRGBA(x: x, y: y, SIMD4(0.05, 0.9, 0.1, 1))
        }
    }
    let different = try await pipeline.assessQualityPair(
        front: SyntheticCharacter.cgImage(),
        side: unrelated.cgImage()!,
        sideFileName: "unrelated.png"
    )
    #expect(different.warnings.contains {
        if case let .possibleDifferentCharacter(fileName, probability) = $0 {
            return fileName == "unrelated.png" && probability >= 0.5
        }
        return false
    })
}

@Test func qualityPairAssessmentDecodesLegacyExpressionConfidenceKey() throws {
    // Backward compatibility: archives saved before the
    // `expressionConfidence` -> `faceReadabilityConfidence` rename must still
    // decode, from both plist (the archive's real persistence format) and
    // JSON (easier to eyeball the key names in this test).
    let legacy = QualityPairAssessmentLegacy(
        sameCharacterConfidence: 0.82,
        expressionConfidence: 0.61,
        warnings: []
    )

    let plistEncoder = PropertyListEncoder()
    plistEncoder.outputFormat = .binary
    let plistData = try plistEncoder.encode(legacy)
    let decodedFromPlist = try PropertyListDecoder().decode(QualityPairAssessment.self, from: plistData)
    #expect(abs(decodedFromPlist.sameCharacterConfidence - 0.82) < 0.001)
    #expect(abs(decodedFromPlist.faceReadabilityConfidence - 0.61) < 0.001)
    #expect(decodedFromPlist.warnings.isEmpty)

    let jsonData = try JSONEncoder().encode(legacy)
    let decodedFromJSON = try JSONDecoder().decode(QualityPairAssessment.self, from: jsonData)
    #expect(abs(decodedFromJSON.faceReadabilityConfidence - 0.61) < 0.001)

    // Re-encoding writes the new key only, not the legacy one.
    let reencoded = try JSONEncoder().encode(decodedFromJSON)
    let reencodedObject = try JSONSerialization.jsonObject(with: reencoded) as? [String: Any]
    #expect(reencodedObject?["faceReadabilityConfidence"] != nil)
    #expect(reencodedObject?["expressionConfidence"] == nil)
}

/// Mirrors the pre-rename `QualityPairAssessment` shape (the
/// `expressionConfidence` key), used only to produce a legacy-format payload
/// for the decode test above.
private struct QualityPairAssessmentLegacy: Codable {
    var sameCharacterConfidence: Float
    var expressionConfidence: Float
    var warnings: [QualityPairWarning]
}

private actor FaceEstimatorCallCounter {
    private var value = 0
    func increment() { value += 1 }
    func read() -> Int { value }
}

private struct CountingFaceEstimator: FaceLayoutEstimating {
    let counter: FaceEstimatorCallCounter

    func estimateLayout(context: AnalysisContext, subjectMask: FloatPlane) async -> FaceLayout? {
        await counter.increment()
        let width = CGFloat(context.originalImage.width)
        let height = CGFloat(context.originalImage.height)
        return FaceLayout(
            headRect: CGRect(x: width * 0.2, y: height * 0.05, width: width * 0.6, height: height * 0.5),
            eyeLeftRect: CGRect(x: width * 0.32, y: height * 0.25, width: width * 0.12, height: height * 0.07),
            eyeRightRect: CGRect(x: width * 0.56, y: height * 0.25, width: width * 0.12, height: height * 0.07),
            mouthRect: CGRect(x: width * 0.43, y: height * 0.42, width: width * 0.14, height: height * 0.05),
            confidence: 1
        )
    }
}

@Test func qualityBuildReusesTheFrontPlanInsteadOfEstimatingItAgain() async throws {
    let counter = FaceEstimatorCallCounter()
    let pipeline = AutoRigPipeline(faceEstimator: CountingFaceEstimator(counter: counter))
    _ = try await pipeline.makeQualityArchive(
        front: SyntheticCharacter.cgImage(), side: SyntheticCharacter.cgImage(),
        sideDirection: .right, sideFileName: "side.png"
    )
    // Pair assessment evaluates front+side once, then each avatar build once.
    // A fifth call would mean the depth-rig plan was recomputed separately.
    #expect(await counter.read() == 4)
}

@Test func sameCharacterConfidenceIsHighForAnIdenticalImagePair() async throws {
    let pipeline = AutoRigPipeline()
    let assessment = try await pipeline.assessQualityPair(
        front: SyntheticCharacter.cgImage(),
        side: SyntheticCharacter.cgImage(),
        sideFileName: "identical.png"
    )
    #expect(assessment.sameCharacterConfidence > 0.8)
}

@Test func sameCharacterConfidenceDropsForARecoloredVariant() async throws {
    // Same silhouette (so head-width/coverage similarity stay ~1), but skin
    // and shirt colors swapped for a very different palette — isolates the
    // color histogram signal introduced by the P2 same-character heuristic.
    var recolored = SyntheticCharacter.bitmap()
    for y in 0..<recolored.height {
        for x in 0..<recolored.width {
            let pixel = recolored.rgba(x: x, y: y)
            guard pixel.w > 0.01 else { continue }
            if pixel.x > 0.9, pixel.z < 0.85 {
                // was skin (0.98, 0.86, 0.76) -> deep purple
                recolored.setRGBA(x: x, y: y, SIMD4(0.1, 0.05, 0.4, pixel.w))
            } else if pixel.z > 0.8 {
                // was shirt (0.55, 0.65, 0.9) -> bright green
                recolored.setRGBA(x: x, y: y, SIMD4(0.1, 0.8, 0.15, pixel.w))
            }
        }
    }

    let pipeline = AutoRigPipeline()
    let same = try await pipeline.assessQualityPair(
        front: SyntheticCharacter.cgImage(),
        side: SyntheticCharacter.cgImage(),
        sideFileName: "identical.png"
    )
    let recoloredAssessment = try await pipeline.assessQualityPair(
        front: SyntheticCharacter.cgImage(),
        side: recolored.cgImage()!,
        sideFileName: "recolored.png"
    )
    #expect(same.sameCharacterConfidence - recoloredAssessment.sameCharacterConfidence > 0.15)
}

@Test func qualityArchiveRoundTrips() async throws {
    let archive = try await AutoRigPipeline().makeQualityArchive(
        front: SyntheticCharacter.cgImage(),
        side: SyntheticCharacter.cgImage(),
        sideDirection: .right,
        sideFileName: "side.png"
    )
    let restored = try QualityAvatarArchive(data: archive.data())
    #expect(restored.formatVersion == QualityAvatarArchive.currentFormatVersion)
    #expect(restored.sideDirection == .right)
    #expect(restored.front.rig == archive.front.rig)
    #expect(restored.side.rig == archive.side.rig)
}

@Test func qualityArchivePersistsPresentationModeAndLegacyDefaultsTo3D() async throws {
    var archive = try await AutoRigPipeline().makeQualityArchive(
        front: SyntheticCharacter.cgImage(), side: SyntheticCharacter.cgImage(),
        sideDirection: .right, sideFileName: "side.png"
    )
    archive.preferredPresentationMode = .twoD
    let restored = try QualityAvatarArchive(data: archive.data())
    #expect(restored.preferredPresentationMode == .twoD)

    var object = try #require(PropertyListSerialization.propertyList(
        from: archive.data(), options: [], format: nil
    ) as? [String: Any])
    object.removeValue(forKey: "preferredPresentationMode")
    let legacyData = try PropertyListSerialization.data(fromPropertyList: object, format: .binary, options: 0)
    #expect(try QualityAvatarArchive(data: legacyData).preferredPresentationMode == .threeD)
}

// MARK: - Planner & layers

private func makePlan() async -> (PartPlan, Bitmap, FloatPlane) {
    let bitmap = SyntheticCharacter.bitmap()
    let context = AnalysisContext(originalImage: bitmap.cgImage()!, analysis: bitmap)
    let mask = (await AlphaSubjectMaskProvider().mask(for: context))!
    let layout = (await AnimeFaceEstimator().estimateLayout(context: context, subjectMask: mask))!
    let plan = PartPlanner.plan(
        layout: layout,
        subjectMask: mask,
        imageWidth: bitmap.width,
        imageHeight: bitmap.height
    )
    return (plan, bitmap, mask)
}

@Test func plannerSurvivesLayoutEntirelyOutsideTheImage() {
    // Regression: `.intersection` of disjoint rects yields the null rect
    // (infinite coordinates); passing it downstream trapped in Int().
    let layout = FaceLayout(
        headRect: CGRect(x: -500, y: -500, width: 100, height: 100),
        eyeLeftRect: CGRect(x: -480, y: -470, width: 20, height: 10),
        eyeRightRect: CGRect(x: -440, y: -470, width: 20, height: 10),
        mouthRect: CGRect(x: -460, y: -430, width: 15, height: 8),
        confidence: 1
    )
    let plan = PartPlanner.plan(
        layout: layout,
        subjectMask: FloatPlane(width: 4, height: 4, fill: 1),
        imageWidth: 200,
        imageHeight: 260
    )
    let bounds = CGRect(x: 0, y: 0, width: 200, height: 260)
    for rect in [plan.subjectRect, plan.headRect, plan.eyeLeftRect, plan.eyeRightRect, plan.mouthRect] {
        #expect(!rect.isNull)
        #expect(rect.minX.isFinite && rect.minY.isFinite)
        #expect(bounds.contains(rect))
        #expect(rect.width > 0 && rect.height > 0)
    }
}

@Test func plannedRectsStayInBounds() async {
    let (plan, bitmap, _) = await makePlan()
    let bounds = CGRect(x: 0, y: 0, width: bitmap.width, height: bitmap.height)
    for rect in [plan.subjectRect, plan.headRect, plan.eyeLeftRect, plan.eyeRightRect, plan.mouthRect] {
        #expect(bounds.contains(rect))
        #expect(rect.width > 0 && rect.height > 0)
    }
    #expect(plan.collarHeight > 0)
}

@Test func layerFactoryProducesConsistentLayers() async {
    let (plan, bitmap, mask) = await makePlan()
    let layers = LayerFactory.extract(source: bitmap, subjectMask: mask, plan: plan)

    // Sizes match the planned rects.
    #expect(layers.head.width == Int(plan.headRect.maxX.rounded(.up)) - Int(plan.headRect.minX))
    #expect(layers.body.width > 0 && layers.body.height > 0)

    // Head layer is transparent below the neck line.
    let neckLocalY = Int(plan.neckY) - Int(plan.headRect.minY)
    if neckLocalY < layers.head.height {
        for x in stride(from: 0, to: layers.head.width, by: 7) {
            #expect(layers.head.alpha(x: x, y: min(layers.head.height - 1, neckLocalY + 1)) < 0.05)
        }
    }

    // Body keeps collar fill inside the head zone just above the neck.
    let collarProbeY = Int(plan.neckY) - 2 - Int(plan.subjectRect.minY)
    let collarProbeX = Int(plan.headRect.midX) - Int(plan.subjectRect.minX)
    #expect(layers.body.alpha(x: collarProbeX, y: collarProbeY) > 0.2)

    // Body is transparent where the upper head was (above the collar).
    let headProbeY = Int(plan.headRect.minY) + 6 - Int(plan.subjectRect.minY)
    if headProbeY >= 0 {
        #expect(layers.body.alpha(x: collarProbeX, y: headProbeY) < 0.05)
    }

    // Eye cutout corners are feathered to transparent.
    #expect(layers.eyeLeft.alpha(x: 0, y: 0) < 0.05)

    // Eye hole on the head layer was inpainted with skin, not left transparent.
    let eyeLocalX = Int(SyntheticCharacter.eyeLeftCenter.x) - Int(plan.headRect.minX)
    let eyeLocalY = Int(SyntheticCharacter.eyeLeftCenter.y) - Int(plan.headRect.minY)
    let inpainted = layers.head.rgba(x: eyeLocalX, y: eyeLocalY)
    #expect(inpainted.w > 0.5)
    // Skin-ish (red channel dominant), not the dark eye color.
    #expect(inpainted.x > inpainted.z)
}

// MARK: - Rig document & archive

@Test func rigDocumentRoundTripsThroughJSON() async throws {
    let (plan, _, _) = await makePlan()
    let rig = BindingSynthesizer.makeRig(plan: plan)
    let data = try JSONEncoder().encode(rig)
    let decoded = try JSONDecoder().decode(AvatarRig.self, from: data)
    #expect(decoded == rig)
}

@Test func synthesizedRigHasExpectedStructure() async {
    let (plan, _, _) = await makePlan()
    let rig = BindingSynthesizer.makeRig(plan: plan)

    #expect(rig.parts.count == 5)
    #expect(rig.firstPart(ofKind: .head)?.parentID == "body")
    #expect(rig.firstPart(ofKind: .eyeLeft)?.parentID == "head")
    #expect(rig.firstPart(ofKind: .mouth)?.parentID == "head")
    #expect(!rig.physics.channels.isEmpty)

    // Pivots normalized, draw order sane (body behind head behind eyes).
    for part in rig.parts {
        #expect(part.pivot.x >= 0 && part.pivot.x <= 1)
        #expect(part.pivot.y >= 0 && part.pivot.y <= 1)
    }
    let order = rig.partsInDrawOrder.map(\.id)
    #expect(order.firstIndex(of: "body")! < order.firstIndex(of: "head")!)
    #expect(order.firstIndex(of: "head")! < order.firstIndex(of: "eyeLeft")!)
}

@Test func avatarArchiveRoundTrips() async throws {
    let avatar = try await AutoRigPipeline().makeAvatar(from: SyntheticCharacter.cgImage())
    let archive = try AvatarArchive(avatar: avatar)
    let data = try archive.data()
    let restored = try AvatarArchive(data: data).makeAvatar()

    #expect(restored.rig == avatar.rig)
    #expect(Set(restored.textures.keys) == Set(avatar.textures.keys))
    for (partID, texture) in restored.textures {
        #expect(texture.width == avatar.textures[partID]!.width)
        #expect(texture.height == avatar.textures[partID]!.height)
    }
}

@Test func archiveRoundTripPreservesPremultipliedPixels() async throws {
    // Regression: textures come back from the PNG archive with *straight*
    // alpha; the renderer must normalize them back to premultiplied or every
    // feathered edge glows white. This asserts the normalization (Bitmap via
    // a premultiplied CGContext) reproduces the original pixels.
    let avatar = try await AutoRigPipeline().makeAvatar(from: SyntheticCharacter.cgImage())
    let archive = try AvatarArchive(avatar: avatar)
    let restored = try AvatarArchive(data: archive.data()).makeAvatar()

    // The eye layer has feathered (partial-alpha) edges — the sensitive case.
    let original = Bitmap(image: avatar.textures["eyeLeft"]!)!
    let roundTripped = Bitmap(image: restored.textures["eyeLeft"]!)!
    #expect(original.width == roundTripped.width)
    #expect(original.height == roundTripped.height)

    var maxDelta: Float = 0
    var sawPartialAlpha = false
    for y in 0..<original.height {
        for x in 0..<original.width {
            let a = original.rgba(x: x, y: y)
            let b = roundTripped.rgba(x: x, y: y)
            maxDelta = max(maxDelta, simd_reduce_max(simd_abs(a - b)))
            if a.w > 0.05 && a.w < 0.95 { sawPartialAlpha = true }
        }
    }
    #expect(sawPartialAlpha) // the test only means something on soft edges
    #expect(maxDelta < 0.03)
}

@Test func sharpenedMaskCommitsSoftEdgesInsteadOfFringing() {
    var source = Bitmap(width: 16, height: 16)
    for y in 0..<16 {
        for x in 0..<16 {
            source.setRGBA(x: x, y: y, SIMD4(0.9, 0.2, 0.2, 1))
        }
    }
    // A mask that is 0.5 everywhere — like a Vision edge over background.
    let mask = FloatPlane(width: 4, height: 4, fill: 0.5)
    let plan = PartPlan(
        imageWidth: 16,
        imageHeight: 16,
        subjectRect: CGRect(x: 0, y: 0, width: 16, height: 16),
        headRect: CGRect(x: 2, y: 1, width: 12, height: 8),
        eyeLeftRect: CGRect(x: 4, y: 3, width: 3, height: 2),
        eyeRightRect: CGRect(x: 9, y: 3, width: 3, height: 2),
        mouthRect: CGRect(x: 6, y: 6, width: 4, height: 2),
        collarHeight: 2
    )

    let soft = LayerFactory.extract(source: source, subjectMask: mask, plan: plan, sharpenMaskEdges: false)
    let sharpened = LayerFactory.extract(source: source, subjectMask: mask, plan: plan, sharpenMaskEdges: true)

    // Probe a body pixel below the neck line (y >= 9).
    #expect(abs(soft.body.alpha(x: 8, y: 12) - 0.5) < 0.05)
    #expect(sharpened.body.alpha(x: 8, y: 12) < 0.02)
}

@Test func autoRigPipelineProducesCompleteAvatar() async throws {
    let avatar = try await AutoRigPipeline().makeAvatar(from: SyntheticCharacter.cgImage())
    #expect(avatar.rig.imageWidth == SyntheticCharacter.size.width)
    #expect(avatar.rig.imageHeight == SyntheticCharacter.size.height)
    #expect(avatar.rig.parts.count == 5)
    for part in avatar.rig.parts {
        #expect(avatar.textures[part.id] != nil, "missing texture for \(part.id)")
        #expect(part.mesh.vertexCount > 0)
    }
}
