import AppKit
import Arils
import CoreGraphics
import Foundation
import NaturalLanguage
import Testing
@testable import pomegranate

@MainActor
struct pomegranateTests {

    // MARK: - LaMa underpaint beta

    @Test func laMaUnderpaintDefaultsOffAndRejectsRemoteEndpoints() {
        #expect(!LaMaInpaintingSettingsStore.defaultEnabled)
        #expect(LaMaInpaintingClient.isAllowedEndpoint(
            URL(string: "http://127.0.0.1:8123/v1/inpaint")!
        ))
        #expect(LaMaInpaintingClient.isAllowedEndpoint(
            URL(string: "http://localhost:8123/v1/inpaint")!
        ))
        #expect(!LaMaInpaintingClient.isAllowedEndpoint(
            URL(string: "https://127.0.0.1:8123/v1/inpaint")!
        ))
        #expect(!LaMaInpaintingClient.isAllowedEndpoint(
            URL(string: "http://example.com/v1/inpaint")!
        ))
        #expect(
            LaMaInpaintingError.server(status: 503, message: "warming up").localizedDescription
                == "LaMa server error 503: warming up"
        )
    }

    @Test func laMaUnavailableGuidanceIncludesTheRealErrorAndSetupCommands() {
        #expect(
            LaMaInpaintingSetupGuidance.unavailableStatus(
                errorDescription: "Could not connect to the server."
            ) == "Unavailable: Could not connect to the server."
        )
        #expect(
            LaMaInpaintingSetupGuidance.bootstrapCommand
                == "scripts/bootstrap-lama-inpainting.sh"
        )
        #expect(
            LaMaInpaintingSetupGuidance.startCommand
                == "scripts/start-lama-inpainting.sh"
        )
    }

    @Test func laMaClientSendsPNGInputsAndAcceptsSameSizePNGOutput() async throws {
        let endpoint = URL(string: "http://127.0.0.1:18124/v1/inpaint")!
        let source = try Self.makeTinyCGImage(red: 0.8, green: 0.1, blue: 0.2)
        let output = try Self.makeTinyCGImage(red: 0.1, green: 0.8, blue: 0.2)
        let outputPNG = try #require(
            NSBitmapImageRep(cgImage: output).representation(using: .png, properties: [:])
        )
        LaMaClientURLProtocol.reset(responseData: outputPNG)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LaMaClientURLProtocol.self]
        let client = LaMaInpaintingClient(
            endpoint: endpoint,
            session: URLSession(configuration: configuration)
        )

        let result = try await client.inpaint(
            OcclusionInpaintingRequest(sourceImage: source, maskImage: source)
        )
        #expect(result.width == source.width)
        #expect(result.height == source.height)
        #expect(client.report == LaMaInpaintingReport(attempts: 1, successes: 1, failures: 0))

        let request = try #require(LaMaClientURLProtocol.recordedRequest())
        let body = try Self.jsonBody(from: request)
        #expect((body["image"] as? String)?.isEmpty == false)
        #expect((body["mask"] as? String)?.isEmpty == false)
    }

    private static func makeTinyCGImage(red: CGFloat, green: CGFloat, blue: CGFloat) throws -> CGImage {
        let context = try #require(CGContext(
            data: nil,
            width: 2,
            height: 2,
            bitsPerComponent: 8,
            bytesPerRow: 8,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(red: red, green: green, blue: blue, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        return try #require(context.makeImage())
    }

    // MARK: - Pet evasion

    @Test func petEvasionObstructionUsesAreaRatioOrCenterCoverage() {
        let pet = CGRect(x: 100, y: 100, width: 100, height: 100)

        #expect(PetEvasionGeometry.isObstructed(
            petFrame: pet,
            by: CGRect(x: 100, y: 100, width: 25, height: 100)
        ))
        #expect(PetEvasionGeometry.isObstructed(
            petFrame: pet,
            by: CGRect(x: 149, y: 149, width: 2, height: 2)
        ))
        #expect(!PetEvasionGeometry.isObstructed(
            petFrame: pet,
            by: CGRect(x: 100, y: 100, width: 10, height: 10)
        ))
    }

    @Test func petEvasionChoosesNearestUnoccupiedFrame() throws {
        let pet = CGRect(x: 740, y: 20, width: 240, height: 300)
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let blockingWindow = CGRect(x: 500, y: 0, width: 500, height: 800)

        let destination = try #require(PetEvasionGeometry.nearestAvailableFrame(
            for: pet,
            in: screen,
            avoiding: [blockingWindow]
        ))

        #expect(destination.maxX < blockingWindow.minX)
        #expect(screen.insetBy(dx: 12, dy: 12).contains(destination))
    }

    @Test func petEvasionFallsBackWhenNoFreeRectangleExists() {
        let screen = CGRect(x: 0, y: 0, width: 800, height: 600)
        let destination = PetEvasionGeometry.nearestAvailableFrame(
            for: CGRect(x: 500, y: 20, width: 260, height: 340),
            in: screen,
            avoiding: [screen]
        )
        #expect(destination == nil)
        #expect(PetEvasionGeometry.isFullscreen(screen, on: screen))
    }

    @Test func petEvasionRequiresPointerPressureInsteadOfWindowOverlapAlone() {
        let pet = CGRect(x: 700, y: 20, width: 260, height: 340)

        #expect(PetEvasionGeometry.isPointerRequestingSpace(
            around: pet,
            pointer: CGPoint(x: pet.minX - 24, y: pet.midY)
        ))
        #expect(!PetEvasionGeometry.isPointerRequestingSpace(
            around: pet,
            pointer: CGPoint(x: pet.midX, y: pet.midY)
        ))
        #expect(!PetEvasionGeometry.isPointerRequestingSpace(
            around: pet,
            pointer: CGPoint(x: 100, y: 100)
        ))
    }

    @Test func petEvasionDestinationKeepsClearOfTheUsersPointer() throws {
        let pet = CGRect(x: 700, y: 20, width: 260, height: 340)
        let pointer = CGPoint(x: 680, y: pet.midY)
        let destination = try #require(PetEvasionGeometry.nearestAvailableFrame(
            for: pet,
            in: CGRect(x: 0, y: 0, width: 1200, height: 800),
            avoiding: [],
            avoidingPoint: pointer
        ))

        #expect(!destination.contains(pointer))
        #expect(destination.origin != pet.origin)
    }

    @Test func petEvasionBetaDefaultsOff() {
        #expect(PetEvasionSettingsStore.defaultEnabled == false)
    }

    @Test func petEvasionStateMachineWaitsThenMovesAndReturnsAfterHysteresis() {
        let start = Date(timeIntervalSince1970: 1_000)
        let destination = CGRect(x: 20, y: 20, width: 260, height: 340)
        let profile = EvasionProfiles.profile(for: .calm)
        let policy = PetEvasionPolicy(returnDelay: 8, cooldown: 15)
        var machine = PetEvasionStateMachine()

        let anticipating = machine.update(
            obstructed: true,
            destination: destination,
            focusedWindowIsFullscreen: false,
            manualPlacementProtected: false,
            profile: profile,
            policy: policy,
            now: start
        )
        #expect(anticipating == .none)
        #expect(machine.phase == .anticipating)

        let moving = machine.update(
            obstructed: true,
            destination: destination,
            focusedWindowIsFullscreen: false,
            manualPlacementProtected: false,
            profile: profile,
            policy: policy,
            now: start.addingTimeInterval(0.21)
        )
        #expect(moving == .move(to: destination))
        machine.movementCompleted(at: start.addingTimeInterval(0.75))
        #expect(machine.phase == .displaced)

        #expect(machine.update(
            obstructed: false,
            homeObstructed: true,
            destination: nil,
            focusedWindowIsFullscreen: false,
            manualPlacementProtected: false,
            profile: profile,
            policy: policy,
            now: start.addingTimeInterval(1)
        ) == .none)
        #expect(machine.phase == .displaced)

        #expect(machine.update(
            obstructed: false,
            destination: nil,
            focusedWindowIsFullscreen: false,
            manualPlacementProtected: false,
            profile: profile,
            policy: policy,
            now: start.addingTimeInterval(16)
        ) == .none)
        #expect(machine.update(
            obstructed: false,
            destination: nil,
            focusedWindowIsFullscreen: false,
            manualPlacementProtected: false,
            profile: profile,
            policy: policy,
            now: start.addingTimeInterval(23.9)
        ) == .none)
        #expect(machine.update(
            obstructed: false,
            destination: nil,
            focusedWindowIsFullscreen: false,
            manualPlacementProtected: false,
            profile: profile,
            policy: policy,
            now: start.addingTimeInterval(24)
        ) == .returnHome)
    }

    @Test func petEvasionManualPlacementAndFullscreenUseSafeFallbacks() {
        let now = Date(timeIntervalSince1970: 2_000)
        let destination = CGRect(x: 10, y: 10, width: 100, height: 100)
        let profile = EvasionProfiles.profile(for: .cute)
        let policy = PetEvasionPolicy()
        var machine = PetEvasionStateMachine()

        #expect(machine.update(
            obstructed: true,
            destination: destination,
            focusedWindowIsFullscreen: false,
            manualPlacementProtected: true,
            profile: profile,
            policy: policy,
            now: now
        ) == .ghost)
        #expect(machine.phase == .settled)

        #expect(machine.update(
            obstructed: true,
            destination: nil,
            focusedWindowIsFullscreen: true,
            manualPlacementProtected: false,
            profile: profile,
            policy: policy,
            now: now
        ) == .hide)
    }

    @Test func petEvasionProfilesAndOfficialMappingsAreDataDriven() {
        let profiles = EvasionStyle.allCases.map(EvasionProfiles.profile(for:))
        #expect(profiles.count == 5)
        #expect(EvasionProfiles.profile(for: .cute).bodyCue == .startledHop)
        #expect(EvasionProfiles.profile(for: .robot).soundEffect == .systemBeep)
        #expect(PetEvasionStyleResolver.style(officialCharacterID: "pome-default", importedStyle: .robot) == .cute)
        #expect(PetEvasionStyleResolver.style(officialCharacterID: nil, importedStyle: .robot) == .robot)
        #expect(PetEvasionStyleResolver.style(officialCharacterID: nil, importedStyle: nil) == .calm)
    }

    @Test func trilobiteOwnsConversationCaptureNotificationsWithoutContentView() {
        let notificationCenter = NotificationCenter()
        let trilobite = TrilobiteEngine(notificationCenter: notificationCenter)

        #expect(!trilobite.conversationAudioCaptureActive)

        notificationCenter.post(name: .pomegranateSpeechCaptureWillStart, object: nil)
        #expect(trilobite.conversationAudioCaptureActive)
        #expect(trilobite.snapshot.audioLevel == 0)

        notificationCenter.post(name: .pomegranateSpeechCaptureDidStop, object: nil)
        #expect(!trilobite.conversationAudioCaptureActive)
    }

    @Test func cherryConnectionDelaysMotionAfterStateChange() async throws {
        let core = HesitateCore()
        core.request(.surprised)

        let connection = CherryConnection()
        let immediate = connection.parameters(from: core.snapshot, at: core.snapshot.requestedAt)
        let settled = connection.parameters(from: core.snapshot, at: core.snapshot.requestedAt.addingTimeInterval(1.0))

        #expect(immediate.mouthOpen < settled.mouthOpen)
        #expect(settled.state == .surprised)
    }

    // MARK: - Cherry Connection: cross-fade transitions (A)

    @Test func cherryConnectionCrossFadesPoseFromPreviousStateImmediatelyAfterTransition() async throws {
        // idle's baseline pose (headTilt -2, eyeScale 1, browLift 0, mouthSlant 0.04) should still
        // be showing right at `requestedAt`, before the hesitant delay has had any chance to ease
        // toward thinking's pose (headTilt 8, eyeScale 0.88, browLift -4, mouthSlant -0.12).
        let core = HesitateCore()
        #expect(core.snapshot.state == .idle)
        core.request(.thinking)

        let connection = CherryConnection()
        let immediate = connection.parameters(from: core.snapshot, at: core.snapshot.requestedAt)

        #expect(abs(immediate.headTilt - (-2)) < 0.01)
        #expect(abs(immediate.eyeScale - 1) < 0.01)
        #expect(abs(immediate.browLift - 0) < 0.01)
        #expect(abs(immediate.mouthSlant - 0.04) < 0.01)
    }

    @Test func cherryConnectionSettlesPoseIntoNewStateAfterTransitionCompletes() async throws {
        let core = HesitateCore()
        core.request(.thinking)

        let connection = CherryConnection()
        let settled = connection.parameters(
            from: core.snapshot,
            at: core.snapshot.requestedAt.addingTimeInterval(2.0)
        )

        #expect(abs(settled.headTilt - 8) < 0.05)
        #expect(abs(settled.eyeScale - 0.88) < 0.05)
        #expect(abs(settled.browLift - (-4)) < 0.05)
        #expect(abs(settled.mouthSlant - (-0.12)) < 0.05)
    }

    @Test func cherryConnectionRequestingSameStateDoesNotRetriggerTransition() async throws {
        let core = HesitateCore()
        core.request(.thinking)
        let firstRequestedAt = core.snapshot.requestedAt
        let firstPreviousState = core.snapshot.previousState

        // Requesting the already-current state again must not reset `previousState`/`requestedAt`
        // — otherwise a settled pose would jump back into a fresh cross-fade for no reason.
        core.request(.thinking)

        #expect(core.snapshot.requestedAt == firstRequestedAt)
        #expect(core.snapshot.previousState == firstPreviousState)
    }

    @Test func cherryConnectionAmbientBodyLiftStaysContinuousAcrossStateTransition() async throws {
        // Breathing (bodyLift) must be a pure function of time, unaffected by the hesitant lag.
        // Under the old behavior (`bodyLift = breathing * lag`), `lag` is exactly 0 at
        // `requestedAt`, so bodyLift would be pinned to 0 right at the instant of every state
        // change, no matter what point in the breathing cycle time was at. Holding `awkwardness`
        // fixed (so only the transition itself varies) and sampling exactly at `requestedAt`
        // across many phases of the breathing cycle catches that regression: bodyLift must track
        // the same continuous sine wave whether or not a transition just started.
        let connection = CherryConnection()
        let awkwardness = 0.5

        for offsetSeconds in stride(from: 0.0, through: 20.0, by: 1.3) {
            let requestedAt = Date(timeIntervalSinceReferenceDate: 1_000 + offsetSeconds)

            let steadySnapshot = HesitateSnapshot(
                state: .idle,
                previousState: .idle,
                confidence: 0.58,
                awkwardness: awkwardness,
                speechEnergy: 0.10,
                requestedAt: requestedAt.addingTimeInterval(-30)
            )
            let justTransitionedSnapshot = HesitateSnapshot(
                state: .surprised,
                previousState: .idle,
                confidence: 0.18,
                awkwardness: awkwardness,
                speechEnergy: 0.68,
                requestedAt: requestedAt
            )

            let steady = connection.parameters(from: steadySnapshot, at: requestedAt)
            let justTransitioned = connection.parameters(from: justTransitionedSnapshot, at: requestedAt)

            #expect(abs(justTransitioned.bodyLift - steady.bodyLift) < 0.01)
        }
    }

    // MARK: - Cherry Connection: unified deterministic blinking (B)

    @Test func cherryConnectionBlinkAmountIsDeterministicForTheSameSnapshotAndTime() async throws {
        let core = HesitateCore()
        let connection = CherryConnection()
        let date = core.snapshot.requestedAt.addingTimeInterval(12.345)

        let first = connection.parameters(from: core.snapshot, at: date)
        let second = connection.parameters(from: core.snapshot, at: date)

        #expect(first.eyeOpen == second.eyeOpen)
    }

    @Test func cherryConnectionBlinksRoughlyEveryTwoToSixSeconds() async throws {
        // Sample eyeOpen densely over two minutes and count how many times it dips into a
        // "blinking" region (a proxy for a blink event peak). With an average interval of
        // 3.2 - awkwardness*0.8 seconds (plus an occasional low-probability double-blink), the
        // number of blink events across 120 seconds should land in a broad, non-brittle band
        // around the expected count rather than being wildly sparse or dense.
        let core = HesitateCore()
        let connection = CherryConnection()
        let start = core.snapshot.requestedAt.addingTimeInterval(10) // clear of the startup transition blink
        let duration = 120.0
        let step = 0.01

        var blinkEventCount = 0
        var wasBlinking = false
        var sampleTime = 0.0
        while sampleTime < duration {
            let parameters = connection.parameters(
                from: core.snapshot,
                at: start.addingTimeInterval(sampleTime)
            )
            let isBlinking = parameters.eyeOpen < 0.5
            if isBlinking && !wasBlinking {
                blinkEventCount += 1
            }
            wasBlinking = isBlinking
            sampleTime += step
        }

        let averageInterval = 3.2 - core.snapshot.awkwardness * 0.8
        let expectedCount = duration / averageInterval
        // Allow generous slack for jitter and the occasional double-blink inflating the count.
        #expect(Double(blinkEventCount) > expectedCount * 0.5)
        #expect(Double(blinkEventCount) < expectedCount * 1.8)
    }

    @Test func cherryConnectionEyeOpenReachesNearFullClosureAtBlinkPeaks() async throws {
        // The blink waveform should still be able to fully close the eye (eyeOpen close to the
        // 0.05 floor) at its peak, confirming the gaussian blink shape survived unification.
        let core = HesitateCore()
        let connection = CherryConnection()
        let start = core.snapshot.requestedAt.addingTimeInterval(10)

        var minimumEyeOpen = Double.greatestFiniteMagnitude
        var sampleTime = 0.0
        while sampleTime < 30 {
            let parameters = connection.parameters(
                from: core.snapshot,
                at: start.addingTimeInterval(sampleTime)
            )
            minimumEyeOpen = min(minimumEyeOpen, parameters.eyeOpen)
            sampleTime += 0.005
        }

        #expect(minimumEyeOpen < 0.15)
    }

    // MARK: - Cherry Connection: motion context integration (D)

    @Test func cherryConnectionContextFreeOverloadsStayIdenticalAndSkipTheOverlay() async throws {
        // ContentView's preview path never passes a `MotionContext` — it must keep producing
        // exactly the pre-D output (no ambient touch/speaking overlay folded in), which is why
        // the context-free overloads route through `coreParameters` directly rather than through
        // the context-aware entry point with a `.preview` context.
        let core = HesitateCore()
        core.request(.thinking)
        let connection = CherryConnection()
        let date = core.snapshot.requestedAt.addingTimeInterval(3.7)

        let legacy = connection.parameters(from: core.snapshot, at: date)
        let viaTrilobiteOverload = connection.parameters(from: core.snapshot, trilobite: .inactive, at: date)

        #expect(legacy.bodyLift == viaTrilobiteOverload.bodyLift)
        #expect(legacy.headTilt == viaTrilobiteOverload.headTilt)
        #expect(legacy.headBob == viaTrilobiteOverload.headBob)
        #expect(legacy.eyeScale == viaTrilobiteOverload.eyeScale)
        #expect(legacy.mouthSlant == viaTrilobiteOverload.mouthSlant)
        #expect(legacy.browLift == viaTrilobiteOverload.browLift)
        #expect(legacy.cheekWarmth == viaTrilobiteOverload.cheekWarmth)
        #expect(legacy.mouthOpen == viaTrilobiteOverload.mouthOpen)
        #expect(legacy.eyeOpen == viaTrilobiteOverload.eyeOpen)
    }

    @Test func cherryConnectionAllFalseContextReproducesOldPetFloatingViewUntouchedOverlay() async throws {
        // The old `petParameters(at:touched:)` always applied its ambient overlay terms
        // (`sin(t*1.45)*2.6` on bodyLift, `sin(t*0.72)*2.8` on headTilt, etc.) regardless of
        // `touched`/`isSpeaking`/`isListening` — those flags only switched which *variant* of the
        // overlay played. So an all-false `MotionContext` must still show the overlay applied
        // (i.e. differ from the context-free path), matching the old pet-only behavior exactly.
        let core = HesitateCore()
        let connection = CherryConnection()
        let date = core.snapshot.requestedAt.addingTimeInterval(3.7)
        let t = date.timeIntervalSinceReferenceDate

        let contextFree = connection.parameters(from: core.snapshot, trilobite: .inactive, at: date)
        let allFalseContext = connection.parameters(
            from: core.snapshot,
            trilobite: .inactive,
            context: MotionContext(touched: false, isSpeaking: false, isListening: false),
            at: date
        )
        let viaPreviewContext = connection.parameters(
            from: core.snapshot,
            trilobite: .inactive,
            context: .preview,
            at: date
        )

        let expectedBodyLift = contextFree.bodyLift + sin(t * 1.45) * 2.6
        let expectedHeadTilt = contextFree.headTilt + sin(t * 0.72) * 2.8

        #expect(abs(allFalseContext.bodyLift - expectedBodyLift) < 0.0001)
        #expect(abs(allFalseContext.headTilt - expectedHeadTilt) < 0.0001)
        #expect(allFalseContext.bodyLift == viaPreviewContext.bodyLift)
        #expect(allFalseContext.headTilt == viaPreviewContext.headTilt)
    }

    @Test func cherryConnectionTouchedContextAppliesHappyBounceAndWiderEyes() async throws {
        // Touched context should reproduce the old PetFloatingView touched overlay: a wider-eyed
        // look (eyeScale >= 1.08) and extra cheek warmth (>= 0.72), ported verbatim from the old
        // `petParameters(at:touched:)`.
        let core = HesitateCore()
        let connection = CherryConnection()
        let date = core.snapshot.requestedAt.addingTimeInterval(5.0)

        let touchedParameters = connection.parameters(
            from: core.snapshot,
            trilobite: .inactive,
            context: MotionContext(touched: true),
            at: date
        )
        let untouchedParameters = connection.parameters(
            from: core.snapshot,
            trilobite: .inactive,
            context: .preview,
            at: date
        )

        #expect(touchedParameters.eyeScale >= 1.08 - 0.0001)
        #expect(touchedParameters.cheekWarmth >= 0.72 - 0.0001)
        #expect(touchedParameters.eyeScale >= untouchedParameters.eyeScale)
    }

    @Test func cherryConnectionSpeakingContextOverridesMouthOpen() async throws {
        // While `isSpeaking` with no `speechEnergy` supplied (the phase-E fallback path — no live
        // audio signal available yet), mouthOpen should follow the legacy
        // `0.18 + abs(sin(t*8.4))*0.48` sine flap, matching the original ported mouth-chatter
        // override from the old speaking overlay.
        let core = HesitateCore()
        let connection = CherryConnection()
        let date = core.snapshot.requestedAt.addingTimeInterval(8.25)
        let t = date.timeIntervalSinceReferenceDate

        let parameters = connection.parameters(
            from: core.snapshot,
            trilobite: .inactive,
            context: MotionContext(isSpeaking: true),
            at: date
        )

        let expectedFloor = 0.18 + abs(sin(t * 8.4)) * 0.48
        #expect(parameters.mouthOpen >= expectedFloor - 0.0001)
    }

    // MARK: - Phase E: real-audio-driven mouth flap

    @Test func cherryConnectionUsesEnergyMappingWhenSpeechEnergyIsSupplied() async throws {
        // Once a live `speechEnergy` value is available, mouthOpen must follow
        // `SpeechEnergyMouthMapping.mouthOpen(forEnergy:)` rather than the legacy sine flap.
        let core = HesitateCore()
        let connection = CherryConnection()
        let date = core.snapshot.requestedAt.addingTimeInterval(8.25)

        let lowEnergy = connection.parameters(
            from: core.snapshot,
            trilobite: .inactive,
            context: MotionContext(isSpeaking: true, speechEnergy: 0.05),
            at: date
        )
        let highEnergy = connection.parameters(
            from: core.snapshot,
            trilobite: .inactive,
            context: MotionContext(isSpeaking: true, speechEnergy: 0.95),
            at: date
        )

        let expectedLow = SpeechEnergyMouthMapping.mouthOpen(forEnergy: 0.05)
        let expectedHigh = SpeechEnergyMouthMapping.mouthOpen(forEnergy: 0.95)

        #expect(abs(lowEnergy.mouthOpen - expectedLow) < 0.0001)
        #expect(abs(highEnergy.mouthOpen - expectedHigh) < 0.0001)
        #expect(highEnergy.mouthOpen > lowEnergy.mouthOpen)
    }

    @Test func speechEnergyMouthMappingIsMonotonicAndClosesNearZeroEnergy() {
        // The energy->mouthOpen curve must be monotonic in energy, and stay close to its
        // near-closed floor at zero energy (never fully snapping shut to 0, matching other resting
        // mouthOpen baselines elsewhere in CherryConnection).
        var previous = SpeechEnergyMouthMapping.mouthOpen(forEnergy: 0)
        #expect(abs(previous - SpeechEnergyMouthMapping.closedFloor) < 0.0001)

        for energyTenth in 1...10 {
            let energy = Double(energyTenth) / 10.0
            let value = SpeechEnergyMouthMapping.mouthOpen(forEnergy: energy)
            #expect(value >= previous)
            #expect(value <= SpeechEnergyMouthMapping.openCeiling + 0.0001)
            previous = value
        }
    }

    @Test func speechEnergyMouthMappingClampsOutOfRangeEnergy() {
        #expect(SpeechEnergyMouthMapping.mouthOpen(forEnergy: -5) == SpeechEnergyMouthMapping.closedFloor)
        #expect(abs(SpeechEnergyMouthMapping.mouthOpen(forEnergy: 5) - SpeechEnergyMouthMapping.openCeiling) < 0.0001)
    }

    @Test func speechEnergyEnvelopeAttacksFasterThanItReleases() {
        // Stepping toward a higher target should move further in one step than stepping the same
        // distance toward a lower target, given the same elapsed time — i.e. attack is snappier
        // than release, so the mouth opens quickly but eases closed instead of snapping shut.
        let deltaTime = 0.05

        var risingEnvelope = SpeechEnergyEnvelope()
        risingEnvelope = risingEnvelope.stepping(toward: 1.0, deltaTime: deltaTime)

        var fallingEnvelope = SpeechEnergyEnvelope(value: 1.0)
        fallingEnvelope = fallingEnvelope.stepping(toward: 0.0, deltaTime: deltaTime)

        let attackDistance = risingEnvelope.value
        let releaseDistance = 1.0 - fallingEnvelope.value

        #expect(attackDistance > releaseDistance)
    }

    @Test func speechEnergyEnvelopeConvergesToTargetOverTime() {
        var envelope = SpeechEnergyEnvelope()
        for _ in 0..<200 {
            envelope = envelope.stepping(toward: 0.7, deltaTime: 1.0 / 30.0)
        }
        #expect(abs(envelope.value - 0.7) < 0.01)

        for _ in 0..<200 {
            envelope = envelope.stepping(toward: 0.1, deltaTime: 1.0 / 30.0)
        }
        #expect(abs(envelope.value - 0.1) < 0.01)
    }

    @Test func speechEnergyEnvelopeNormalizedLevelMapsDecibelsMonotonically() {
        let silent = SpeechEnergyEnvelope.normalizedLevel(fromDecibels: -80, silenceFloor: -50)
        let mid = SpeechEnergyEnvelope.normalizedLevel(fromDecibels: -25, silenceFloor: -50)
        let loud = SpeechEnergyEnvelope.normalizedLevel(fromDecibels: 0, silenceFloor: -50)

        #expect(silent == 0)
        #expect(mid > 0 && mid < 1)
        #expect(abs(loud - 1) < 0.0001)
    }

    @Test func systemVoicePseudoEnergyRisesThenDecaysWithinThePulse() {
        let duration = 0.4
        let start = PetSpeechOutput.systemVoicePseudoEnergy(elapsed: 0, pulseDuration: duration)
        let peak = PetSpeechOutput.systemVoicePseudoEnergy(elapsed: duration * 0.15, pulseDuration: duration)
        let end = PetSpeechOutput.systemVoicePseudoEnergy(elapsed: duration, pulseDuration: duration)

        #expect(peak > start)
        #expect(peak > end)
    }

    @Test func cherryConnectionListeningMouthStaysQuietRegardlessOfMicLevel() async throws {
        // Listening must not carry mouth chatter tied to the *user's* mic level — the pet is
        // listening, not talking. mouthOpen while listening should sit at the flat resting value
        // (0.12) regardless of `trilobite.audioLevel`, unlike the old behavior where chatter scaled
        // with the listening resting energy (0.72) and (via `currentInputEnergy`) the live mic
        // level too.
        let connection = CherryConnection()
        let snapshot = HesitateSnapshot(
            state: .listening,
            previousState: .listening,
            confidence: 0.5,
            awkwardness: 0.3,
            speechEnergy: 0.72,
            requestedAt: Date(timeIntervalSinceReferenceDate: 0)
        )

        var quietTrilobite = TrilobiteInputSnapshot.inactive
        quietTrilobite.audioLevel = 0
        var loudTrilobite = TrilobiteInputSnapshot.inactive
        loudTrilobite.audioLevel = 1.0

        var sampleTime = 50.0
        while sampleTime < 60.0 {
            let date = Date(timeIntervalSinceReferenceDate: sampleTime)
            let quiet = connection.parameters(from: snapshot, trilobite: quietTrilobite, at: date)
            let loud = connection.parameters(from: snapshot, trilobite: loudTrilobite, at: date)

            #expect(abs(quiet.mouthOpen - 0.12) < 0.0001)
            #expect(abs(loud.mouthOpen - 0.12) < 0.0001)
            sampleTime += 0.3
        }
    }

    @Test func cherryConnectionListeningNodsMoreWithHigherMicLevel() async throws {
        // In place of mouth chatter, listening should show a small extra head-bob "nod" that
        // amplifies with the mic level, capped modestly (per spec, up to roughly +2 on headBob).
        let connection = CherryConnection()
        let snapshot = HesitateSnapshot(
            state: .listening,
            previousState: .listening,
            confidence: 0.5,
            awkwardness: 0.3,
            speechEnergy: 0.72,
            requestedAt: Date(timeIntervalSinceReferenceDate: 0)
        )

        func headBobRange(audioLevel: Double) -> ClosedRange<Double> {
            var trilobite = TrilobiteInputSnapshot.inactive
            trilobite.audioLevel = audioLevel
            var minBob = Double.greatestFiniteMagnitude
            var maxBob = -Double.greatestFiniteMagnitude
            var sampleTime = 50.0
            while sampleTime < 60.0 {
                let parameters = connection.parameters(
                    from: snapshot,
                    trilobite: trilobite,
                    at: Date(timeIntervalSinceReferenceDate: sampleTime)
                )
                minBob = min(minBob, parameters.headBob)
                maxBob = max(maxBob, parameters.headBob)
                sampleTime += 0.05
            }
            return minBob...maxBob
        }

        let quietRange = headBobRange(audioLevel: 0)
        let loudRange = headBobRange(audioLevel: 1.0)

        let quietSpan = quietRange.upperBound - quietRange.lowerBound
        let loudSpan = loudRange.upperBound - loudRange.lowerBound

        #expect(loudSpan > quietSpan)
        // Amplitude stays modest: the extra nod term is capped at 2.0 in amplitude, so the total
        // span shouldn't blow up disproportionately versus the quiet baseline.
        #expect(loudSpan - quietSpan < 4.5)
    }

    @Test func cherryConnectionPropagatesIsSpeakingFromContextOnly() async throws {
        // `MotionParameters.isSpeaking` must reflect `MotionContext.isSpeaking` exactly (not be
        // derived from mouthOpen's magnitude), and every context-free overload must default it to
        // false so renderers never infer speech from ambient mouth chatter alone.
        let core = HesitateCore()
        let connection = CherryConnection()
        let date = core.snapshot.requestedAt.addingTimeInterval(5.0)

        let contextFree = connection.parameters(from: core.snapshot, at: date)
        #expect(contextFree.isSpeaking == false)

        let notSpeaking = connection.parameters(
            from: core.snapshot,
            trilobite: .inactive,
            context: MotionContext(isSpeaking: false),
            at: date
        )
        #expect(notSpeaking.isSpeaking == false)

        let speaking = connection.parameters(
            from: core.snapshot,
            trilobite: .inactive,
            context: MotionContext(isSpeaking: true),
            at: date
        )
        #expect(speaking.isSpeaking == true)
    }

    // MARK: - Cherry Connection: saccadic gaze model (C)

    @Test func cherryConnectionGazeIsDeterministicForSameSnapshotAndTime() async throws {
        let core = HesitateCore()
        let connection = CherryConnection()
        let date = core.snapshot.requestedAt.addingTimeInterval(42.5)

        let first = connection.parameters(from: core.snapshot, at: date)
        let second = connection.parameters(from: core.snapshot, at: date)

        #expect(first.gazeX == second.gazeX)
        #expect(first.gazeY == second.gazeY)
    }

    @Test func cherryConnectionGazeMostlyHoldsStillDuringFixations() async throws {
        // Sample gaze densely over a long idle window and measure frame-to-frame movement. Most
        // samples should show only small jitter (fixation), with movement above the jitter band
        // only during the brief saccade windows — i.e. "mostly still" should dominate.
        let core = HesitateCore()
        let connection = CherryConnection()
        let start = core.snapshot.requestedAt.addingTimeInterval(20) // clear of transition blend
        let duration = 60.0
        let step = 0.02

        var previous: (x: Double, y: Double)?
        var stillSampleCount = 0
        var totalSampleCount = 0
        var sampleTime = 0.0
        while sampleTime < duration {
            let parameters = connection.parameters(from: core.snapshot, at: start.addingTimeInterval(sampleTime))
            if let previous {
                let movement = abs(parameters.gazeX - previous.x) + abs(parameters.gazeY - previous.y)
                totalSampleCount += 1
                if movement < 0.6 {
                    stillSampleCount += 1
                }
            }
            previous = (parameters.gazeX, parameters.gazeY)
            sampleTime += step
        }

        let stillFraction = Double(stillSampleCount) / Double(totalSampleCount)
        #expect(stillFraction > 0.7)
    }

    @Test func cherryConnectionGazeSaccadesCompleteQuickly() async throws {
        // During a saccade, the gaze should traverse from one fixation point to the next within a
        // short window (<= ~0.2s), rather than smoothly drifting over seconds like the old
        // continuous sine-wave gaze.
        let core = HesitateCore()
        let connection = CherryConnection()
        let start = core.snapshot.requestedAt.addingTimeInterval(20)
        let duration = 40.0
        let step = 0.01

        var previous: (time: Double, x: Double, y: Double)?
        var maxSaccadeSpanForLargeJump = 0.0
        var sampleTime = 0.0
        var largeJumpStartTime: Double?
        while sampleTime < duration {
            let parameters = connection.parameters(from: core.snapshot, at: start.addingTimeInterval(sampleTime))
            if let previous {
                let movement = abs(parameters.gazeX - previous.x) + abs(parameters.gazeY - previous.y)
                if movement > 1.0 {
                    if largeJumpStartTime == nil {
                        largeJumpStartTime = previous.time
                    }
                } else if let jumpStart = largeJumpStartTime {
                    maxSaccadeSpanForLargeJump = max(maxSaccadeSpanForLargeJump, previous.time - jumpStart)
                    largeJumpStartTime = nil
                }
            }
            previous = (sampleTime, parameters.gazeX, parameters.gazeY)
            sampleTime += step
        }

        // Idle's saccade duration is 0.16s; allow slack for sampling granularity and jitter.
        #expect(maxSaccadeSpanForLargeJump < 0.35)
    }

    @Test func cherryConnectionGazeStateRangesStayWithinSpecifiedBounds() async throws {
        // Long-run sample of each state's gaze and confirm min/max stay within the specified
        // fixation ranges (plus jitter/saccade overshoot slack).
        func sampleRange(state: MotionState, duration: Double, audioLevel: Double = 0) -> (xRange: ClosedRange<Double>, yRange: ClosedRange<Double>) {
            let connection = CherryConnection()
            let snapshot = HesitateSnapshot(
                state: state,
                previousState: state,
                confidence: 0.5,
                awkwardness: 0.5,
                speechEnergy: 0.3,
                requestedAt: Date(timeIntervalSinceReferenceDate: 0)
            )
            var trilobite = TrilobiteInputSnapshot.inactive
            trilobite.audioLevel = audioLevel

            var minX = Double.greatestFiniteMagnitude
            var maxX = -Double.greatestFiniteMagnitude
            var minY = Double.greatestFiniteMagnitude
            var maxY = -Double.greatestFiniteMagnitude
            var sampleTime = 100.0 // clear of the requestedAt transition
            while sampleTime < 100.0 + duration {
                let parameters = connection.parameters(
                    from: snapshot,
                    trilobite: trilobite,
                    at: Date(timeIntervalSinceReferenceDate: sampleTime)
                )
                minX = min(minX, parameters.gazeX)
                maxX = max(maxX, parameters.gazeX)
                minY = min(minY, parameters.gazeY)
                maxY = max(maxY, parameters.gazeY)
                sampleTime += 0.02
            }
            return (minX...maxX, minY...maxY)
        }

        let idle = sampleRange(state: .idle, duration: 120)
        #expect(idle.xRange.lowerBound > -10)
        #expect(idle.xRange.upperBound < 10)
        #expect(idle.yRange.lowerBound > -5)
        #expect(idle.yRange.upperBound < 5)

        let thinking = sampleRange(state: .thinking, duration: 120)
        #expect(thinking.xRange.lowerBound > -16)
        #expect(thinking.xRange.upperBound < -4)
        #expect(thinking.yRange.lowerBound > 1)
        #expect(thinking.yRange.upperBound < 9)

        let listening = sampleRange(state: .listening, duration: 60)
        #expect(listening.xRange.lowerBound > -6)
        #expect(listening.xRange.upperBound < 6)
        #expect(listening.yRange.lowerBound > -4)
        #expect(listening.yRange.upperBound < 4)

        let listeningLoud = sampleRange(state: .listening, duration: 60, audioLevel: 1.0)
        #expect(listeningLoud.xRange.upperBound - listeningLoud.xRange.lowerBound
            >= listening.xRange.upperBound - listening.xRange.lowerBound - 0.5)

        let surprised = sampleRange(state: .surprised, duration: 20)
        #expect(surprised.xRange.lowerBound > -4)
        #expect(surprised.xRange.upperBound < 4)
        #expect(surprised.yRange.lowerBound > -4)
        #expect(surprised.yRange.upperBound < 4)
    }

    @Test func cherryConnectionTouchedGazeBiasesUpward() async throws {
        // Touched context biases idle's gaze fixation center upward (yCenter around -2) versus
        // the untouched idle center (0).
        let connection = CherryConnection()
        let snapshot = HesitateSnapshot(
            state: .idle,
            previousState: .idle,
            confidence: 0.5,
            awkwardness: 0.3,
            speechEnergy: 0.1,
            requestedAt: Date(timeIntervalSinceReferenceDate: 0)
        )

        var touchedYSum = 0.0
        var untouchedYSum = 0.0
        var sampleCount = 0.0
        var sampleTime = 50.0
        while sampleTime < 130.0 {
            let touched = connection.parameters(
                from: snapshot,
                trilobite: .inactive,
                context: MotionContext(touched: true),
                at: Date(timeIntervalSinceReferenceDate: sampleTime)
            )
            let untouched = connection.parameters(
                from: snapshot,
                trilobite: .inactive,
                context: .preview,
                at: Date(timeIntervalSinceReferenceDate: sampleTime)
            )
            touchedYSum += touched.gazeY
            untouchedYSum += untouched.gazeY
            sampleCount += 1
            sampleTime += 0.5
        }

        #expect(touchedYSum / sampleCount < untouchedYSum / sampleCount)
    }

    @Test func cherryConnectionGazeDoesNotJumpAtStateTransitionMoment() async throws {
        // At the exact moment a transition is requested (`lag == 0`), gaze must equal the
        // previous state's gaze model value, not jump straight to the new state's — otherwise the
        // pet's eyes would visibly snap the instant a new state is requested.
        let core = HesitateCore()
        #expect(core.snapshot.state == .idle)

        // Let idle settle for a while so we're mid-fixation/saccade cycle, not at t=0.
        let requestTime = core.snapshot.requestedAt.addingTimeInterval(37.0)

        let connection = CherryConnection()
        let idleOnlySnapshot = HesitateSnapshot(
            state: .idle,
            previousState: .idle,
            confidence: core.snapshot.confidence,
            awkwardness: core.snapshot.awkwardness,
            speechEnergy: core.snapshot.speechEnergy,
            requestedAt: core.snapshot.requestedAt
        )
        let transitionSnapshot = HesitateSnapshot(
            state: .thinking,
            previousState: .idle,
            confidence: 0.36,
            awkwardness: 0.72,
            speechEnergy: 0.34,
            requestedAt: requestTime
        )

        let idleGaze = connection.parameters(from: idleOnlySnapshot, at: requestTime)
        let justTransitioned = connection.parameters(from: transitionSnapshot, at: requestTime)

        #expect(abs(justTransitioned.gazeX - idleGaze.gazeX) < 0.01)
        #expect(abs(justTransitioned.gazeY - idleGaze.gazeY) < 0.01)
    }

    @Test func manualAndAutomaticBrainRoutingStayExplicit() {
        let manual = PomeAgentPreferences(
            routingPolicy: .manual,
            selectedBrain: .codex,
            automaticExternalBrain: .codex,
            codexServerURL: "ws://127.0.0.1:4500",
            claudeCodeBridgeURL: "http://127.0.0.1:4510",
            workspacePath: "/tmp/project"
        )
        #expect(manual.resolvedBrain(for: "こんにちは") == .codex)

        var automatic = manual
        automatic.routingPolicy = .automatic
        #expect(automatic.resolvedBrain(for: "今日はどうだった？") == .onDevice)
        #expect(automatic.resolvedBrain(for: "What is the latest news?") == .onDevice)
        #expect(automatic.resolvedBrain(for: "Tell me the contest result") == .onDevice)
        #expect(automatic.resolvedBrain(for: "このファイルのバグを修正して") == .codex)
        #expect(automatic.resolvedBrain(for: "Run the tests and fix the build") == .codex)

        automatic.automaticExternalBrain = .claudeCode
        #expect(automatic.resolvedBrain(for: "Implement this feature") == .claudeCode)
    }

    @Test func claudeCodeIsImplementedWhileAntigravityFallsBackOnDevice() {
        let preferences = PomeAgentPreferences(
            routingPolicy: .manual,
            selectedBrain: .claudeCode,
            automaticExternalBrain: .antigravity,
            codexServerURL: "ws://127.0.0.1:4500",
            claudeCodeBridgeURL: "http://127.0.0.1:4510",
            workspacePath: ""
        )

        #expect(preferences.resolvedBrain(for: "anything") == .claudeCode)

        var antigravity = preferences
        antigravity.selectedBrain = .antigravity
        #expect(antigravity.resolvedBrain(for: "anything") == .onDevice)
    }

    @Test func officialPersonalityCannotBeOverriddenByImportedCharacterSettings() {
        let original = PetPersonalityStore.customPersonality
        defer { PetPersonalityStore.customPersonality = original }

        PetPersonalityStore.customPersonality = "Speak like a pirate."

        #expect(PetPersonalityStore.instruction(for: nil).contains("pirate"))
        #expect(!PetPersonalityStore.instruction(for: "pome-default").contains("pirate"))
        #expect(PetPersonalityStore.instruction(for: "pome-mint").contains("Aoi"))
    }

    @Test func importedPersonalityIsTrimmedAndBounded() {
        let original = PetPersonalityStore.customPersonality
        defer { PetPersonalityStore.customPersonality = original }

        PetPersonalityStore.customPersonality = "   \(String(repeating: "a", count: 900))   "

        #expect(PetPersonalityStore.customPersonality.count == 800)
        #expect(!PetPersonalityStore.customPersonality.hasPrefix(" "))
    }

    @Test func codexJSONValueRoundTripsMixedPayloads() throws {
        let value = CodexJSONValue.object([
            "method": .string("turn/start"),
            "id": .number(3),
            "params": .object([
                "enabled": .bool(true),
                "input": .array([.string("hello"), .null])
            ])
        ])

        let data = try JSONEncoder().encode(value)
        let decoded = try JSONDecoder().decode(CodexJSONValue.self, from: data)

        #expect(decoded == value)
    }

    @Test func codexAppServerOnlyAllowsLoopbackConnections() {
        #expect(CodexAppServerSession.isAllowedServerURL("ws://127.0.0.1:4500"))
        #expect(CodexAppServerSession.isAllowedServerURL("wss://localhost:4500"))
        #expect(CodexAppServerSession.isAllowedServerURL("ws://[::1]:4500"))
        #expect(!CodexAppServerSession.isAllowedServerURL("https://127.0.0.1:4500"))
        #expect(!CodexAppServerSession.isAllowedServerURL("ws://example.com:4500"))
    }

    @Test func claudeCodeBridgeOnlyAllowsLoopbackConnections() {
        #expect(ClaudeCodeBridgeSession.isAllowedBridgeURL("http://127.0.0.1:4510"))
        #expect(ClaudeCodeBridgeSession.isAllowedBridgeURL("https://localhost:4510"))
        #expect(ClaudeCodeBridgeSession.isAllowedBridgeURL("http://[::1]:4510"))
        #expect(!ClaudeCodeBridgeSession.isAllowedBridgeURL("ws://127.0.0.1:4510"))
        #expect(!ClaudeCodeBridgeSession.isAllowedBridgeURL("http://example.com:4510"))
        #expect(!ClaudeCodeBridgeSession.isAllowedBridgeURL("http://127.0.0.1:4510/remote"))
    }

    @Test func claudeCodeApprovalDetailShowsToolAndExactInput() {
        let detail = ClaudeCodeBridgeSession.approvalDetail(
            toolName: "Bash",
            input: .object([
                "command": .string("swift test"),
                "description": .string("Run package tests")
            ])
        )

        #expect(detail.contains("run a command"))
        #expect(detail.contains("swift test"))
        #expect(detail.contains("Run package tests"))
    }

    @Test func codexPermissionApprovalDetailShowsExactScope() {
        let permissions = CodexJSONValue.object([
            "network": .object(["enabled": .bool(true)]),
            "fileSystem": .object([
                "write": .array([.string("/tmp/project")])
            ])
        ])

        let detail = CodexAppServerSession.permissionApprovalDetail(
            permissions: permissions,
            cwd: "/tmp/project",
            reason: "Run the requested build"
        )

        #expect(detail.contains("Run the requested build"))
        #expect(detail.contains("/tmp/project"))
        #expect(detail.contains("\"network\""))
        #expect(detail.contains("\"enabled\" : true"))
    }

    @Test func codexCancellationAnswersOutstandingApprovalBeforeInterrupting() {
        let command = CodexApprovalRequest(
            requestID: .number(7),
            kind: .command,
            title: "Allow this command?",
            detail: "xcodebuild",
            requestedPermissions: nil
        )
        let permissions = CodexApprovalRequest(
            requestID: .number(8),
            kind: .permissions,
            title: "Grant additional access?",
            detail: "Network access",
            requestedPermissions: .object(["network": .bool(true)])
        )

        #expect(
            CodexAppServerSession.approvalResult(
                for: command,
                approved: false,
                cancelsTurn: true
            )["decision"] == .string("cancel")
        )
        #expect(
            CodexAppServerSession.approvalResult(
                for: permissions,
                approved: false,
                cancelsTurn: true
            )["permissions"] == .object([:])
        )
    }

    @Test func ollamaSessionIncludesPersonalityInstructionInSystemMessage() async throws {
        let host = "pomegranate-personality.test"
        OllamaClientURLProtocol.reset(host: host)
        OllamaClientURLProtocol.setResponses([
            .success(#"{"models":[{"name":"local-model"}]}"#),
            .success(
                #"{"message":{"content":"{\"response\":\"Ahoy.\",\"motion_state\":\"idle\"}"},"done":true}"#
            )
        ], for: host)
        let client = OllamaClient(
            endpoint: URL(string: "http://\(host)")!,
            session: Self.stubbedURLSession()
        )
        let session = OllamaSession(client: client)

        await session.connect()
        await session.send(
            "Hello",
            to: HesitateCore(),
            personalityInstruction: "Speak like a pirate."
        )

        let requests = OllamaClientURLProtocol.requests(for: host)
        #expect(requests.count == 2)
        let body = try Self.jsonBody(from: requests[1])
        let messages = try #require(body["messages"] as? [[String: Any]])
        let systemMessage = try #require(messages.first?["content"] as? String)
        #expect(systemMessage.contains("Character direction: Speak like a pirate."))
    }

    @Test func ollamaSessionRejectsEmptyStreamWithoutCommittingItToHistory() async throws {
        let host = "pomegranate-empty-stream.test"
        OllamaClientURLProtocol.reset(host: host)
        OllamaClientURLProtocol.setResponses([
            .success(#"{"models":[{"name":"local-model"}]}"#),
            .success(#"{"message":{"content":""},"done":true}"#),
            .success(
                #"{"message":{"content":"{\"response\":\"Recovered.\",\"motion_state\":\"idle\"}"},"done":true}"#
            )
        ], for: host)
        let client = OllamaClient(
            endpoint: URL(string: "http://\(host)")!,
            session: Self.stubbedURLSession()
        )
        let session = OllamaSession(client: client)

        await session.connect()
        do {
            try await session.sendStreaming("First attempt", to: HesitateCore()) { _ in }
            Issue.record("An empty stream should fail before it is committed to history.")
        } catch let error as OllamaClientError {
            guard case .emptyResponse = error else {
                Issue.record("Unexpected Ollama error: \(error.localizedDescription)")
                return
            }
        }

        await session.send("Retry", to: HesitateCore())

        let requests = OllamaClientURLProtocol.requests(for: host)
        #expect(requests.count == 3)
        let body = try Self.jsonBody(from: requests[2])
        let messages = try #require(body["messages"] as? [[String: Any]])
        let userMessages = messages.filter { $0["role"] as? String == "user" }
        #expect(userMessages.count == 1)
        #expect(userMessages.first?["content"] as? String == "Retry")
    }

    @Test func ollamaModelResolutionKeepsAvailablePreferenceAndFallsBackSafely() {
        let models = [OllamaModel(name: "first"), OllamaModel(name: "preferred")]

        #expect(
            OllamaSession.resolvedModelName(
                availableModels: models,
                preferredModel: "preferred"
            ) == "preferred"
        )
        #expect(
            OllamaSession.resolvedModelName(
                availableModels: models,
                preferredModel: "missing"
            ) == "first"
        )
    }

    @Test func lmStudioClientListsOnlyConversationalModelsFromNativeAPI() async throws {
        let host = "pomegranate-lmstudio-models.test"
        OllamaClientURLProtocol.reset(host: host)
        OllamaClientURLProtocol.setResponses([
            .success(
                #"{"models":[{"type":"embedding","key":"text-embed"},{"type":"llm","key":"local-chat"}]}"#
            )
        ], for: host)
        let client = LMStudioClient(
            endpoint: URL(string: "http://\(host):1234")!,
            session: Self.stubbedURLSession()
        )

        let models = try await client.models()

        #expect(models.map(\.name) == ["local-chat"])
        let request = try #require(OllamaClientURLProtocol.requests(for: host).first)
        #expect(request.url?.path == "/api/v1/models")
    }

    @Test func lmStudioClientUsesOpenAICompatibleStructuredChat() async throws {
        let host = "pomegranate-lmstudio-chat.test"
        OllamaClientURLProtocol.reset(host: host)
        OllamaClientURLProtocol.setResponses([
            .success(
                #"{"choices":[{"message":{"content":"{\"response\":\"Hello.\",\"motion_state\":\"idle\",\"tts\":{\"emotion\":\"neutral\",\"intensity\":0.5,\"speaking_rate\":1.0}}"}}]}"#
            )
        ], for: host)
        let client = LMStudioClient(
            endpoint: URL(string: "http://\(host):1234")!,
            session: Self.stubbedURLSession()
        )

        let reply = try await client.chat(
            model: "local-chat",
            messages: [OllamaChatMessage(role: .user, content: "Hello")]
        )

        #expect(reply.contains("Hello."))
        let request = try #require(OllamaClientURLProtocol.requests(for: host).first)
        #expect(request.url?.path == "/v1/chat/completions")
        let body = try Self.jsonBody(from: request)
        #expect(body["model"] as? String == "local-chat")
        #expect(body["stream"] as? Bool == false)
        #expect(body["response_format"] != nil)
        #expect(body["draft_model"] == nil)
    }

    @Test func lmStudioClientStreamsOpenAICompatibleSSE() async throws {
        let host = "pomegranate-lmstudio-stream.test"
        OllamaClientURLProtocol.reset(host: host)
        OllamaClientURLProtocol.setResponses([
            .success(
                """
                data: {"choices":[{"delta":{"content":"Hello"}}]}

                data: {"choices":[{"delta":{"content":" there."}}]}

                data: [DONE]

                """
            )
        ], for: host)
        let client = LMStudioClient(
            endpoint: URL(string: "http://\(host):1234")!,
            session: Self.stubbedURLSession()
        )
        var deltas: [String] = []

        let reply = try await client.chatStream(
            model: "local-chat",
            messages: [OllamaChatMessage(role: .user, content: "Hello")]
        ) { delta in
            deltas.append(delta)
        }

        #expect(reply == "Hello there.")
        #expect(deltas == ["Hello", " there."])
        let request = try #require(OllamaClientURLProtocol.requests(for: host).first)
        #expect(request.url?.path == "/v1/chat/completions")
        #expect(try Self.jsonBody(from: request)["stream"] as? Bool == true)
    }

    @Test func localAIConnectChecksBothAndPrefersLMStudio() async throws {
        let ollamaHost = "pomegranate-local-ai-ollama.test"
        let lmStudioHost = "pomegranate-local-ai-lmstudio.test"
        OllamaClientURLProtocol.reset(host: ollamaHost)
        OllamaClientURLProtocol.reset(host: lmStudioHost)
        OllamaClientURLProtocol.setResponses([
            .success(#"{"models":[{"name":"ollama-model"}]}"#)
        ], for: ollamaHost)
        OllamaClientURLProtocol.setResponses([
            .success(#"{"models":[{"type":"llm","key":"lm-studio-model"}]}"#)
        ], for: lmStudioHost)
        let session = OllamaSession(
            client: OllamaClient(
                endpoint: URL(string: "http://\(ollamaHost)")!,
                session: Self.stubbedURLSession()
            ),
            lmStudioClient: LMStudioClient(
                endpoint: URL(string: "http://\(lmStudioHost):1234")!,
                session: Self.stubbedURLSession()
            )
        )

        await session.connect()

        #expect(session.connectionState == .connected)
        #expect(session.activeProvider == .lmStudio)
        #expect(session.availableProviders == [.lmStudio, .ollama])
        #expect(session.models.map(\.name) == ["lm-studio-model"])
        #expect(session.selectedModel == "lm-studio-model")
        #expect(OllamaClientURLProtocol.requests(for: lmStudioHost).count == 1)
        #expect(OllamaClientURLProtocol.requests(for: ollamaHost).count == 1)
    }

    @Test func localAIConnectFallsBackToOllamaWhenLMStudioHasNoLLM() async {
        let ollamaHost = "pomegranate-local-ai-fallback-ollama.test"
        let lmStudioHost = "pomegranate-local-ai-fallback-lmstudio.test"
        OllamaClientURLProtocol.reset(host: ollamaHost)
        OllamaClientURLProtocol.reset(host: lmStudioHost)
        OllamaClientURLProtocol.setResponses([
            .success(#"{"models":[{"name":"ollama-model"}]}"#)
        ], for: ollamaHost)
        OllamaClientURLProtocol.setResponses([
            .success(#"{"models":[{"type":"embedding","key":"embed-only"}]}"#)
        ], for: lmStudioHost)
        let session = OllamaSession(
            client: OllamaClient(
                endpoint: URL(string: "http://\(ollamaHost)")!,
                session: Self.stubbedURLSession()
            ),
            lmStudioClient: LMStudioClient(
                endpoint: URL(string: "http://\(lmStudioHost):1234")!,
                session: Self.stubbedURLSession()
            )
        )

        await session.connect()

        #expect(session.activeProvider == .ollama)
        #expect(session.selectedModel == "ollama-model")
    }

    // MARK: - Arils AI alignment

    @Test func arilsAIAlignmentParserReadsFencedJSONAndConvertsNormalizedCoordinates() throws {
        let response = """
        Proposed alignment:
        ```json
        {
          "operation": "POME_ARILS_FACE_LAYOUT_V1",
          "head": {"x": 0.20, "y": 0.10, "width": 0.60, "height": 0.70},
          "eye_left": {"x": 0.34, "y": 0.30, "width": 0.10, "height": 0.08},
          "eye_right": {"x": 0.56, "y": 0.30, "width": 0.10, "height": 0.08},
          "mouth": {"x": 0.43, "y": 0.50, "width": 0.14, "height": 0.08},
          "confidence": 0.82,
          "explanation": "Moved the head boundary above the torso."
        }
        ```
        """

        let result = try ArilsAIAdjustmentParser.parse(
            response,
            imageSize: CGSize(width: 1_000, height: 800),
            provider: .claudeCode
        )

        #expect(result.provider == .claudeCode)
        #expect(result.layout.headRect == CGRect(x: 200, y: 80, width: 600, height: 560))
        #expect(result.layout.eyeLeftRect == CGRect(x: 340, y: 240, width: 100, height: 64))
        #expect(result.layout.mouthRect == CGRect(x: 430, y: 400, width: 140, height: 64))
        #expect(abs(result.confidence - 0.82) < 0.0001)
    }

    @Test func arilsAIAlignmentParserRejectsMouthAboveEyes() {
        let response = """
        {
          "operation": "POME_ARILS_FACE_LAYOUT_V1",
          "head": {"x": 0.20, "y": 0.10, "width": 0.60, "height": 0.70},
          "eye_left": {"x": 0.34, "y": 0.30, "width": 0.10, "height": 0.08},
          "eye_right": {"x": 0.56, "y": 0.30, "width": 0.10, "height": 0.08},
          "mouth": {"x": 0.43, "y": 0.20, "width": 0.14, "height": 0.08},
          "confidence": 0.99,
          "explanation": "Invalid on purpose."
        }
        """

        do {
            _ = try ArilsAIAdjustmentParser.parse(
                response,
                imageSize: CGSize(width: 1_000, height: 800),
                provider: .ollama
            )
            Issue.record("A mouth above the eyes must never reach the preview.")
        } catch let error as ArilsAIAdjustmentError {
            #expect(error == .invalidGeometry("the mouth must be below the eyes."))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func ollamaArilsAlignmentRequestIncludesImageAndVersionedSchema() async throws {
        let host = "pomegranate-arils-ai.test"
        OllamaClientURLProtocol.reset(host: host)
        OllamaClientURLProtocol.setResponses([
            .success(
                #"{"message":{"content":"{\"operation\":\"POME_ARILS_FACE_LAYOUT_V1\"}"},"done":true}"#
            )
        ], for: host)
        let client = OllamaClient(
            endpoint: URL(string: "http://\(host)")!,
            session: Self.stubbedURLSession()
        )

        _ = try await client.arilsFaceLayoutAdjustment(
            model: "vision-model",
            prompt: "Inspect the markers.",
            imageBase64: "cG5n"
        )

        let request = try #require(OllamaClientURLProtocol.requests(for: host).first)
        let body = try Self.jsonBody(from: request)
        #expect(body["model"] as? String == "vision-model")
        #expect(body["stream"] as? Bool == false)
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages.count == 1)
        #expect(messages[0]["content"] as? String == "Inspect the markers.")
        #expect(messages[0]["images"] as? [String] == ["cG5n"])
        let format = try #require(body["format"] as? [String: Any])
        let properties = try #require(format["properties"] as? [String: Any])
        let operation = try #require(properties["operation"] as? [String: Any])
        #expect(operation["enum"] as? [String] == ["POME_ARILS_FACE_LAYOUT_V1"])
    }

    @Test func ollamaResponseParserReadsStructuredMotionState() {
        let reply = OllamaResponseParser.parse(
            #"{"response":"Oh, hello.","motion_state":"surprised","tts":{"emotion":"surprised","intensity":0.85,"speaking_rate":1.15,"performance_note":"A quick, warm intake."}}"#
        )

        #expect(reply.text == "Oh, hello.")
        #expect(reply.motionState == .surprised)
        #expect(reply.speech.emotion == .surprised)
        #expect(reply.speech.intensity == 0.85)
        #expect(reply.speech.speakingRate == 1.15)
        #expect(reply.speech.performanceNote == "A quick, warm intake.")
    }

    @Test func ollamaResponseParserExtractsJSONFromModelFormatting() {
        let reply = OllamaResponseParser.parse(
            """
            Here is the result:
            {"response":"Let me think.","motion_state":"thinking"}
            """
        )

        #expect(reply.text == "Let me think.")
        #expect(reply.motionState == .thinking)
    }

    @Test func ollamaResponseParserFindsJSONAmongUnrelatedBraces() {
        let reply = OllamaResponseParser.parse(
            """
            I considered {another format}, but the model left an unmatched " before:
            ```json
            {"response":"This one is usable.","motion_state":"listening"}
            ```
            """
        )

        #expect(reply.text == "This one is usable.")
        #expect(reply.motionState == .listening)
    }

    @Test func ollamaClientUsesStructuredNonStreamingRequestWithoutPredictionCap() async throws {
        let host = "pomegranate-nonstream.test"
        OllamaClientURLProtocol.reset(host: host)
        OllamaClientURLProtocol.setResponses([
            .success(
                #"{"message":{"content":"{\"response\":\"こんばんは。\",\"motion_state\":\"idle\"}"},"done":true}"#
            )
        ], for: host)
        let client = OllamaClient(
            endpoint: URL(string: "http://\(host)")!,
            session: Self.stubbedURLSession()
        )

        let reply = try await client.chat(
            model: "local-model",
            messages: [OllamaChatMessage(role: .user, content: "こんばんは")]
        )

        #expect(reply.contains("こんばんは。"))
        let requests = OllamaClientURLProtocol.requests(for: host)
        #expect(requests.count == 1)

        let body = try Self.jsonBody(from: requests[0])
        #expect(body["stream"] as? Bool == false)
        #expect(body["keep_alive"] as? String == "10m")
        #expect(body["options"] == nil)
        #expect(body["format"] != nil)
    }

    @Test func ollamaClientFallsBackToPlainNonStreamingWhenStructuredRequestFails() async throws {
        let host = "pomegranate-plain-fallback.test"
        OllamaClientURLProtocol.reset(host: host)
        OllamaClientURLProtocol.setResponses([
            .failure(URLError(.badServerResponse)),
            .success(
                #"{"message":{"content":"{\"response\":\"plain fallback ok\",\"motion_state\":\"idle\"}"},"done":true}"#
            )
        ], for: host)
        let client = OllamaClient(
            endpoint: URL(string: "http://\(host)")!,
            session: Self.stubbedURLSession()
        )

        let reply = try await client.chat(
            model: "local-model",
            messages: [OllamaChatMessage(role: .user, content: "Googleの本社はどこ？")]
        )

        #expect(reply.contains("plain fallback ok"))
        let requests = OllamaClientURLProtocol.requests(for: host)
        #expect(requests.count == 2)
        #expect(try Self.jsonBody(from: requests[0])["stream"] as? Bool == false)
        #expect(try Self.jsonBody(from: requests[0])["format"] != nil)
        #expect(try Self.jsonBody(from: requests[1])["stream"] as? Bool == false)
        #expect(try Self.jsonBody(from: requests[1])["format"] == nil)
    }

    @Test func ollamaClientFallsBackToPlainStreamingWhenNonStreamingRequestsFail() async throws {
        let host = "pomegranate-stream-fallback.test"
        OllamaClientURLProtocol.reset(host: host)
        OllamaClientURLProtocol.setResponses([
            .failure(URLError(.badServerResponse)),
            .failure(URLError(.timedOut)),
            .success(
                #"{"message":{"content":"{\"response\":\"stream fallback ok\",\"motion_state\":\"idle\"}"},"done":true}"#
            )
        ], for: host)
        let client = OllamaClient(
            endpoint: URL(string: "http://\(host)")!,
            session: Self.stubbedURLSession()
        )

        let reply = try await client.chat(
            model: "local-model",
            messages: [OllamaChatMessage(role: .user, content: "Appleの製品を3つ教えて")]
        )

        #expect(reply.contains("stream fallback ok"))
        let requests = OllamaClientURLProtocol.requests(for: host)
        #expect(requests.count == 3)
        #expect(try Self.jsonBody(from: requests[0])["stream"] as? Bool == false)
        #expect(try Self.jsonBody(from: requests[0])["format"] != nil)
        #expect(try Self.jsonBody(from: requests[1])["stream"] as? Bool == false)
        #expect(try Self.jsonBody(from: requests[1])["format"] == nil)
        #expect(try Self.jsonBody(from: requests[2])["stream"] as? Bool == true)
        #expect(try Self.jsonBody(from: requests[2])["format"] == nil)
    }

    @Test func ollamaResponseParserChoosesBestOfMultipleJSONObjects() {
        let reply = OllamaResponseParser.parse(
            """
            {"debug":true}
            {"message":"A weaker candidate."}
            {"response":"Use the complete answer.","motion_state":"surprised","tts":{"emotion":"happy"}}
            """
        )

        #expect(reply.text == "Use the complete answer.")
        #expect(reply.motionState == .surprised)
        #expect(reply.speech.emotion == .happy)
    }

    @Test func ollamaResponseParserIgnoresBracesInsideResponseText() {
        let reply = OllamaResponseParser.parse(
            """
            Result:
            {"response":"Keep {this} text.","motion_state":"idle"}
            Additional {non-JSON} notes.
            """
        )

        #expect(reply.text == "Keep {this} text.")
        #expect(reply.motionState == .idle)
    }

    @Test func ollamaResponseParserFallsBackSafely() {
        let unknownState = OllamaResponseParser.parse(
            #"{"response":"Still here.","motion_state":"dancing"}"#
        )
        let plainText = OllamaResponseParser.parse("A plain response.")

        #expect(unknownState.text == "Still here.")
        #expect(unknownState.motionState == .idle)
        #expect(unknownState.speech == .fallback)
        #expect(plainText.text == "A plain response.")
        #expect(plainText.motionState == .idle)
        #expect(plainText.speech == .fallback)
    }

    @Test func ollamaMotionStateParserAcceptsConservativeAliases() {
        #expect(OllamaResponseParser.motionState(from: "attentive") == .listening)
        #expect(OllamaResponseParser.motionState(from: " STARTLED ") == .surprised)
        #expect(OllamaResponseParser.motionState(from: nil) == nil)
    }

    @Test func ollamaResponseParserNormalizesUnsafeSpeechMetadata() {
        let reply = OllamaResponseParser.parse(
            #"{"response":"We can try again.","motion_state":"idle","tts":{"emotion":"mysterious","intensity":4.0,"speaking_rate":0.1,"performance_note":"   "}}"#
        )

        #expect(reply.speech.emotion == .neutral)
        #expect(reply.speech.intensity == 1.0)
        #expect(reply.speech.speakingRate == 0.5)
        #expect(reply.speech.performanceNote == nil)
    }

    @Test func ollamaResponseParserIgnoresMalformedSpeechFields() {
        let reply = OllamaResponseParser.parse(
            #"{"response":"Still usable.","motion_state":"thinking","tts":{"emotion":42,"intensity":"loud","speaking_rate":false,"performance_note":["softly"]}}"#
        )

        #expect(reply.text == "Still usable.")
        #expect(reply.motionState == .thinking)
        #expect(reply.speech == .fallback)
    }

    @Test func ollamaResponseParserSupportsEverySpeechEmotion() {
        for emotion in OllamaSpeechEmotion.allCases {
            let reply = OllamaResponseParser.parse(
                #"{"response":"Okay.","tts":{"emotion":"\#(emotion.rawValue)","intensity":0.5,"speaking_rate":1.0}}"#
            )

            #expect(reply.speech.emotion == emotion)
        }
    }

    @Test func speechAudioMeterCalculatesNormalizedRMS() {
        #expect(SpeechAudioMeter.level(from: [Float]()) == 0)
        #expect(SpeechAudioMeter.level(from: [0.1, -0.1]) > 0.49)
        #expect(SpeechAudioMeter.level(from: [1, -1]) == 1)
    }

    @Test func speechSilenceDetectorWaitsForTranscriptAndSilence() {
        var detector = SpeechSilenceDetector(
            minimumLevelThreshold: 0.03,
            requiredSilence: 1.0,
            calibrationDuration: 0
        )

        let beforeTranscript = detector.shouldFinalize(
            audioLevel: 0.01,
            hasTranscript: false,
            at: 0
        )
        let voiceActivity = detector.shouldFinalize(
            audioLevel: 0.2,
            hasTranscript: true,
            at: 0.2
        )
        let shortSilence = detector.shouldFinalize(
            audioLevel: 0.01,
            hasTranscript: true,
            at: 1.1
        )
        let enoughSilence = detector.shouldFinalize(
            audioLevel: 0.01,
            hasTranscript: true,
            at: 1.21
        )

        #expect(!beforeTranscript)
        #expect(!voiceActivity)
        #expect(!shortSilence)
        #expect(enoughSilence)
    }

    @Test func speechSilenceDetectorExtendsForNewVoiceActivity() {
        var detector = SpeechSilenceDetector(
            minimumLevelThreshold: 0.03,
            requiredSilence: 1.0,
            calibrationDuration: 0
        )

        let firstVoice = detector.shouldFinalize(
            audioLevel: 0.1,
            hasTranscript: true,
            at: 0
        )
        let laterVoice = detector.shouldFinalize(
            audioLevel: 0.1,
            hasTranscript: true,
            at: 0.8
        )
        let shortSilence = detector.shouldFinalize(
            audioLevel: 0.01,
            hasTranscript: true,
            at: 1.7
        )
        let enoughSilence = detector.shouldFinalize(
            audioLevel: 0.01,
            hasTranscript: true,
            at: 1.81
        )

        #expect(!firstVoice)
        #expect(!laterVoice)
        #expect(!shortSilence)
        #expect(enoughSilence)
    }

    @Test func speechSilenceDetectorExtendsWhenTranscriptChangesBelowAudioThreshold() {
        var detector = SpeechSilenceDetector(
            minimumLevelThreshold: 0.03,
            requiredSilence: 1.0,
            calibrationDuration: 0
        )

        detector.noteTranscriptActivity(at: 0)
        let beforeSilence = detector.shouldFinalize(
            audioLevel: 0.01,
            hasTranscript: true,
            at: 0.9
        )

        detector.noteTranscriptActivity(at: 0.95)
        let afterTranscriptActivity = detector.shouldFinalize(
            audioLevel: 0.01,
            hasTranscript: true,
            at: 1.5
        )
        let afterEnoughSilence = detector.shouldFinalize(
            audioLevel: 0.01,
            hasTranscript: true,
            at: 1.96
        )

        #expect(!beforeSilence)
        #expect(!afterTranscriptActivity)
        #expect(afterEnoughSilence)
    }

    @Test func speechSilenceDetectorFinalizesAboveLegacyCalibrationCap() {
        var detector = SpeechSilenceDetector(
            minimumLevelThreshold: 0.008,
            requiredSilence: 1.0,
            calibrationDuration: 0.5
        )

        detector.noteTranscriptActivity(at: 0)
        let calibrationStart = detector.shouldFinalize(audioLevel: 0.04, hasTranscript: true, at: 0)
        let calibrationEnd = detector.shouldFinalize(audioLevel: 0.04, hasTranscript: true, at: 0.5)
        let afterSilence = detector.shouldFinalize(audioLevel: 0.04, hasTranscript: true, at: 1.51)

        #expect(!calibrationStart)
        #expect(!calibrationEnd)
        #expect(afterSilence)
    }

    @Test func speechSilenceDetectorDefaultFinalizesAfterShorterPause() {
        var detector = SpeechSilenceDetector(calibrationDuration: 0)

        detector.noteTranscriptActivity(at: 0)
        let tooSoon = detector.shouldFinalize(audioLevel: 0.001, hasTranscript: true, at: 1.0)
        let ready = detector.shouldFinalize(audioLevel: 0.001, hasTranscript: true, at: 1.16)

        #expect(!tooSoon)
        #expect(ready)
    }

    @Test func progressiveSpeechTranscriptKeepsFinalAndVolatileTextSeparate() {
        var transcript = ProgressiveSpeechTranscript()

        #expect(transcript.accept("こんにちは", isFinal: false) == "こんにちは")
        #expect(transcript.accept("こんにちは。", isFinal: true) == "こんにちは。")
        #expect(transcript.accept("今日は", isFinal: false) == "こんにちは。 今日は")
        #expect(transcript.accept("今日は元気です。", isFinal: true) == "こんにちは。 今日は元気です。")
    }

    @Test func progressiveSpeechTranscriptKeepsRepeatedFinalChunks() {
        var transcript = ProgressiveSpeechTranscript()

        #expect(transcript.accept("yes", isFinal: true) == "yes")
        #expect(transcript.accept("yes", isFinal: true) == "yes yes")
    }

    @Test func petSpeechSegmenterSplitsJapaneseSentences() {
        let segments = PetSpeechSegmenter.segments(
            from: "こんにちは。今日は少し考えています！でも、ちゃんとここにいます？"
        )

        #expect(segments == [
            "こんにちは。",
            "今日は少し考えています！",
            "でも、ちゃんとここにいます？"
        ])
    }

    @Test func petSpeechSegmenterSplitsEnglishSentencesAndKeepsClosers() {
        let segments = PetSpeechSegmenter.segments(
            from: #"She said, "Give me a moment." Then she smiled! Are you still there?"#
        )

        #expect(segments == [
            #"She said, "Give me a moment.""#,
            "Then she smiled!",
            "Are you still there?"
        ])
    }

    @Test func petSpeechSegmenterBreaksLongSentencesAtReadablePhrases() {
        let segments = PetSpeechSegmenter.segments(
            from: "まず状況を確認して、必要な情報をゆっくり整理して、それから次にできることを一緒に考えてみましょう。",
            maximumLength: 24
        )

        #expect(segments == [
            "まず状況を確認して、",
            "必要な情報をゆっくり整理して、",
            "それから次にできることを一緒に考えてみましょう。"
        ])
        #expect(segments.allSatisfy { !$0.trimmingCharacters(in: .punctuationCharacters).isEmpty })
    }

    @Test func petSpeechSegmenterCanMakeShortNaturalSpeechPhrases() {
        let segments = PetSpeechSegmenter.segments(
            from: "Googleの本社は、カリフォルニア州マウンテンビューにあります。",
            targetLength: 14,
            maximumLength: 18
        )

        #expect(segments == [
            "Googleの本社は、",
            "カリフォルニア州マウンテンビューに",
            "あります。"
        ])
    }

    @Test func petSpeechSegmenterNormalizesWhitespaceAndDropsEmptyInput() {
        #expect(PetSpeechSegmenter.segments(from: "  Hello,\n\nthere.   Still here. ") == [
            "Hello, there.",
            "Still here."
        ])
        #expect(PetSpeechSegmenter.segments(from: " \n\t ") == [])
    }

    @Test func petSpeechSegmenterKeepsDecimalAndURLPeriodsInsideSentences() {
        let segments = PetSpeechSegmenter.segments(
            from: "Version 2.1 is ready. Visit example.com/docs. 次へ。"
        )

        #expect(segments == [
            "Version 2.1 is ready.",
            "Visit example.com/docs.",
            "次へ。"
        ])
    }

    @Test func officialCharactersReceiveDistinctVoiceProfiles() {
        let profiles = OfficialCharacterCatalog.characters.map {
            PetVoiceProfile.profile(for: $0.id)
        }

        #expect(Set(profiles.map(\.speaker)).count == OfficialCharacterCatalog.characters.count)
        #expect(PetVoiceProfile.profile(for: "pome-default").speaker == "Ono_Anna")
        #expect(PetVoiceProfile.profile(for: "pome-mint").speaker == "Ryan")
        #expect(PetVoiceProfile.profile(for: "pome-night").speaker == "Vivian")
        #expect(PetVoiceProfile.profile(for: "pome-soda").speaker == "Uncle_Fu")
    }

    @Test func voicePresetsStayDistinctAndPreserveCharacterRecommendations() {
        #expect(PetVoicePreset.allCases.count == 5)
        #expect(Set(PetVoicePreset.allCases.map(\.speaker)).count == 5)
        #expect(PetVoicePreset.recommended(for: "pome-default").speaker == "Ono_Anna")
        #expect(PetVoicePreset.recommended(for: "pome-mint").speaker == "Ryan")
        #expect(PetVoicePreset.recommended(for: "pome-night").speaker == "Vivian")
        #expect(PetVoicePreset.recommended(for: "pome-soda").speaker == "Uncle_Fu")
    }

    @Test func voicePresetProfileCarriesUserSpeakingRate() {
        let profile = PetVoicePreset.bright.profile(
            for: "pome-night",
            speakingRateMultiplier: 1.15
        )

        #expect(profile.speaker == "Vivian")
        #expect(profile.speakingRateMultiplier == 1.15)
        #expect(profile.characterDirection.contains("bright"))
    }

    @Test func neuralVoiceInstructionCarriesEmotionWithoutChangingSpokenText() {
        let speech = OllamaSpeechMetadata(
            emotion: .embarrassed,
            intensity: 0.72,
            speakingRate: 0.9,
            performanceNote: "Pause briefly before the final phrase."
        )
        let instruction = PetVoiceProfile.defaultProfile.instruction(for: speech)

        #expect(instruction.contains("照れて戸惑った"))
        #expect(instruction.contains("自然な会話速度"))
        #expect(instruction.contains("吐息"))
        #expect(instruction.contains("72パーセント"))
        #expect(instruction.contains("Pause briefly"))
    }

    @Test func neuralVoiceInstructionDropsBreathingPerformanceNotes() {
        let speech = OllamaSpeechMetadata(
            emotion: .surprised,
            intensity: 0.8,
            speakingRate: 1.0,
            performanceNote: "Take a quick audible breath before speaking."
        )
        let instruction = PetVoiceProfile.defaultProfile.instruction(for: speech)

        #expect(!instruction.contains("Take a quick audible breath"))
        #expect(instruction.contains("最初の言葉から直接"))
    }

    @Test func qwenEnglishInstructionSuppressesBreathingSounds() {
        let speech = OllamaSpeechMetadata(
            emotion: .happy,
            intensity: 0.5,
            speakingRate: 1.0,
            performanceNote: "Take a breath before answering."
        )
        let instruction = PetVoiceProfile.defaultProfile.qwenInstruction(for: speech)

        #expect(instruction.contains("Do not add audible breaths"))
        #expect(instruction.contains("Begin directly with the first word"))
        #expect(!instruction.contains("Take a breath before answering"))
    }

    @Test func neuralSpeechRoutesAllLanguagesByEngineChoice() {
        // `modelName(engine:)` no longer takes the text being spoken: routing is purely by the
        // engine preference, so it is the same for every language (Japanese, English, Chinese,
        // etc.) — Irodori is no longer auto-selected for Japanese.
        #expect(NeuralSpeechClient.modelName(engine: .system) == nil)
        #expect(
            NeuralSpeechClient.modelName(engine: .qwen)
                == NeuralSpeechClient.qwenEnglishModel
        )
    }

    @Test func neuralSpeechLanguageCodeReturnsKnownLanguagesWithHighConfidence() {
        #expect(NeuralSpeechClient.languageCode(for: "こんにちは、元気ですか？") == "Japanese")
        #expect(NeuralSpeechClient.languageCode(for: "Hello, how are you today?") == "English")
        #expect(NeuralSpeechClient.languageCode(for: "你好，最近怎么样？") == "Chinese")
        #expect(NeuralSpeechClient.languageCode(for: "안녕하세요, 잘 지내세요?") == "Korean")
        #expect(NeuralSpeechClient.languageCode(for: "Bonjour, comment ça va aujourd'hui ?") == "French")
        #expect(NeuralSpeechClient.languageCode(for: "Hallo, wie geht es dir heute?") == "German")
        #expect(NeuralSpeechClient.languageCode(for: "Hola, ¿cómo estás hoy?") == "Spanish")
    }

    @Test func neuralSpeechLanguageCodeFallsBackToAutoWhenUnsure() {
        // Empty/whitespace-only text has no dominant language, so the server/model's own
        // auto-detection should be used instead of guessing.
        #expect(NeuralSpeechClient.languageCode(for: "") == "auto")
        #expect(NeuralSpeechClient.languageCode(for: "   ") == "auto")
        #expect(NeuralSpeechClient.languageCode(for: "Hello") == "auto")
        #expect(NeuralSpeechClient.languageCode(for: "承知。準備完了。") == "auto")
    }

    @Test func systemVoiceLanguageMapsMajorLanguagesToBCP47Locales() {
        #expect(PetSpeechOutput.voiceLanguage(for: "こんにちは、元気ですか？") == "ja-JP")
        #expect(PetSpeechOutput.voiceLanguage(for: "Hello, how are you today?") == "en-US")
        #expect(PetSpeechOutput.voiceLanguage(for: "你好，最近怎么样？") == "zh-CN")
        #expect(PetSpeechOutput.voiceLanguage(for: "안녕하세요, 잘 지내세요?") == "ko-KR")
        #expect(PetSpeechOutput.voiceLanguage(for: "Bonjour, comment ça va aujourd'hui ?") == "fr-FR")
        #expect(PetSpeechOutput.voiceLanguage(for: "Hallo, wie geht es dir heute?") == "de-DE")
        #expect(PetSpeechOutput.voiceLanguage(for: "Hola, ¿cómo estás hoy?") == "es-ES")
    }

    @Test func systemVoiceLanguageUsesSafeFallbackWhenUnsure() {
        #expect(PetSpeechOutput.voiceLanguage(for: "") == "en-US")
        #expect(PetSpeechOutput.voiceLanguage(for: "   ") == "en-US")
        #expect(PetSpeechOutput.voiceLanguage(for: "承知。準備完了。") == "ja-JP")
    }

    @Test func speechLanguageContextUsesWholeReplyAndLatchesHighConfidenceLanguage() {
        var context = PetSpeechLanguageContext()
        context.observe("承知。準備完了。")
        #expect(context.detectedLanguage == nil)
        #expect(context.neuralLanguageCode == "auto")
        #expect(context.systemVoiceLanguage == "ja-JP")

        context.observe("このまま続けます。")
        #expect(context.detectedLanguage == .japanese)
        #expect(context.neuralLanguageCode == "Japanese")
        #expect(context.systemVoiceLanguage == "ja-JP")

        context.observe("This later segment must not change the reply voice.")
        #expect(context.detectedLanguage == .japanese)
        #expect(context.neuralLanguageCode == "Japanese")
        #expect(context.systemVoiceLanguage == "ja-JP")
    }

    @Test func systemEngineSkipsNeuralSpeechAttempt() {
        #expect(!PetSpeechOutput.shouldAttemptNeuralVoice(engine: .system))
        #expect(PetSpeechOutput.shouldAttemptNeuralVoice(engine: .qwen))
    }

    @Test func speechTranscriptAccumulatorPreservesLastNonEmptyResult() {
        var accumulator = SpeechTranscriptAccumulator()

        #expect(accumulator.accept("こんにちは") == "こんにちは")
        #expect(accumulator.accept("") == "こんにちは")
        #expect(accumulator.accept(nil) == "こんにちは")
        #expect(accumulator.accept("こんにちは、聞こえますか？") == "こんにちは、聞こえますか？")
    }

    @Test func rigDocumentRoundTripsAsJSON() throws {
        let document = RigDocument.starter(
            imageName: "awkward.png",
            imageSize: CGSize(width: 640, height: 960)
        )

        let encoded = try document.encodedJSON()
        let decoded = try RigDocument.decodeJSON(encoded)

        #expect(decoded == document)
        #expect(decoded.parts.map(\.kind) == [.body, .head, .hair, .leftEye, .rightEye, .mouth])
    }

    // MARK: - Rigged character pivot alignment

    @Test func headAnchoredRotationPreservesDistanceFromThePivot() {
        // Rotating a point around a pivot must be a rigid transform: the distance between the
        // point and the pivot stays constant regardless of the rotation angle. This is the core
        // invariant that keeps a head-attached part (eye/mouth/hair) riding along the same
        // circular arc as the head outline instead of drifting away from it as headTilt grows.
        let pivot = CGPoint(x: 100, y: 200)
        let point = CGPoint(x: 130, y: 210)
        let restingDistance = hypot(point.x - pivot.x, point.y - pivot.y)

        for degrees in stride(from: -20.0, through: 20.0, by: 2.5) {
            let rotated = RiggedCharacterRenderer.headAnchoredRotation(point: point, pivot: pivot, degrees: degrees)
            let rotatedDistance = hypot(rotated.x - pivot.x, rotated.y - pivot.y)
            #expect(abs(rotatedDistance - restingDistance) < 0.0001)
        }
    }

    @Test func headAnchoredRotationIsIdentityAtZeroDegrees() {
        let pivot = CGPoint(x: 50, y: 60)
        let point = CGPoint(x: 70, y: 40)

        let rotated = RiggedCharacterRenderer.headAnchoredRotation(point: point, pivot: pivot, degrees: 0)

        #expect(abs(rotated.x - point.x) < 0.0001)
        #expect(abs(rotated.y - point.y) < 0.0001)
    }

    @Test func headAnchoredRotationKeepsEyeAndMouthOffsetsFromHeadConstantAcrossTilt() {
        // Regression test for the rigged-character "ずれ" bug: before this fix, each head-attached
        // part rotated around its own independent anchorPoint, so the vector from (say) the left
        // eye to the head pivot changed length/direction as headTilt grew — the eye visibly
        // separated from the head. After the fix, every head-attached part's *pivot-relative*
        // offset is rotated by the exact same rigid transform as the head, so the offset from any
        // head-attached part to the head pivot, measured in the pivot's rotated frame, stays
        // constant across tilt angles.
        let pivot = CGPoint(x: 195, y: 300)
        let restingEyePoint = CGPoint(x: 160, y: 270)
        let restingMouthPoint = CGPoint(x: 195, y: 340)

        let restingEyeVector = (dx: restingEyePoint.x - pivot.x, dy: restingEyePoint.y - pivot.y)
        let restingMouthVector = (dx: restingMouthPoint.x - pivot.x, dy: restingMouthPoint.y - pivot.y)
        let restingEyeDistance = hypot(restingEyeVector.dx, restingEyeVector.dy)
        let restingMouthDistance = hypot(restingMouthVector.dx, restingMouthVector.dy)

        for degrees in [-8.0, -4.0, 0.0, 4.0, 8.0] {
            let rotatedEye = RiggedCharacterRenderer.headAnchoredRotation(point: restingEyePoint, pivot: pivot, degrees: degrees)
            let rotatedMouth = RiggedCharacterRenderer.headAnchoredRotation(point: restingMouthPoint, pivot: pivot, degrees: degrees)

            let rotatedEyeDistance = hypot(rotatedEye.x - pivot.x, rotatedEye.y - pivot.y)
            let rotatedMouthDistance = hypot(rotatedMouth.x - pivot.x, rotatedMouth.y - pivot.y)

            #expect(abs(rotatedEyeDistance - restingEyeDistance) < 0.0001)
            #expect(abs(rotatedMouthDistance - restingMouthDistance) < 0.0001)
        }
    }

    @Test func layerExtractorUsesTopOriginLikeOverlay() {
        let normalized = CGRect(x: 0.25, y: 0.30, width: 0.50, height: 0.20)
        let pixelRect = LayerExtractor.pixelRect(
            for: normalized,
            pixelWidth: 800,
            pixelHeight: 1_000
        )

        #expect(pixelRect == CGRect(x: 200, y: 300, width: 400, height: 200))
    }

    @Test func layerExtractorCropsTopOriginImageContent() throws {
        let image = try makeTopRedBottomBlueImage()
        let part = RigPart(
            kind: .head,
            normalizedRect: CGRect(x: 0, y: 0, width: 1, height: 0.5),
            shape: .rectangle,
            anchorPoint: CGPoint(x: 0.5, y: 0.5),
            zIndex: 0
        )

        let layer = try #require(LayerExtractor.layerImage(from: image, part: part))
        let color = try #require(sampleCenterPixel(from: layer))

        #expect(color.red > 0.8)
        #expect(color.blue < 0.2)
    }

    @Test func layerExtractorErasesMovingPartsAtTopOriginCoordinates() throws {
        let image = try makeEraserCoordinateImage()
        let body = RigPart(
            kind: .body,
            normalizedRect: CGRect(x: 0, y: 0, width: 1, height: 1),
            shape: .rectangle,
            anchorPoint: CGPoint(x: 0.5, y: 0.5),
            zIndex: 0
        )
        let eye = RigPart(
            kind: .leftEye,
            normalizedRect: CGRect(x: 4.0 / 12.0, y: 2.0 / 12.0, width: 4.0 / 12.0, height: 2.0 / 12.0),
            shape: .rectangle,
            anchorPoint: CGPoint(x: 0.5, y: 0.5),
            zIndex: 1
        )
        let document = RigDocument(
            version: 1,
            imageName: "coordinates.png",
            imageSize: CGSize(width: 12, height: 12),
            parts: [body, eye]
        )

        let layer = try #require(LayerExtractor.layerImage(from: image, part: body, document: document))
        let topPixel = try #require(sampleTopOriginPixel(from: layer, x: 6, y: 2))
        let bottomPixel = try #require(sampleTopOriginPixel(from: layer, x: 6, y: 9))

        #expect(topPixel.red > 0.7)
        #expect(bottomPixel.red < 0.3)
    }

    @Test func officialPetPayloadStoresOnlyCharacterIdentity() throws {
        let payload = SavedPetCharacter(
            document: nil,
            imageData: nil,
            officialCharacterID: "pome-soda",
            officialExpression: .happy
        )

        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(SavedPetCharacter.self, from: data)

        #expect(decoded.document == nil)
        #expect(decoded.imageData == nil)
        #expect(decoded.officialCharacter?.name == "Haru")
        #expect(decoded.officialExpression == .happy)
    }

    @Test func officialPetPayloadRejectsUnknownCharacterID() {
        let payload = SavedPetCharacter(
            document: nil,
            imageData: nil,
            officialCharacterID: "missing-character",
            officialExpression: .neutral
        )

        #expect(payload.officialCharacter == nil)
        #expect(OfficialCharacterCatalog.character(id: "missing-character").name == "Pome")
    }

    @Test func officialCharacterCatalogKeepsBalancedPresentationLineup() {
        let characters = OfficialCharacterCatalog.characters
        let feminineCount = characters.filter { $0.presentation == .feminine }.count
        let masculineCount = characters.filter { $0.presentation == .masculine }.count

        #expect(characters.count == 4)
        #expect(feminineCount == 2)
        #expect(masculineCount == 2)
        #expect(characters.allSatisfy { $0.assetName != nil })
    }

    @Test func officialCharactersHavePresetRigParts() {
        for character in OfficialCharacterCatalog.characters {
            #expect(character.rigDocument.parts.map(\.kind) == [.body, .head, .hair, .leftEye, .rightEye, .mouth])
            #expect(character.rigDocument.parts.first(where: { $0.kind == .body })?.shape == .rectangle)
            #expect(character.rigDocument.parts.first(where: { $0.kind == .mouth })?.shape == .ellipse)
        }
    }

    @Test func officialFaceOverlayProfilesMatchArtworkCoordinates() throws {
        let expected: [String: ExpectedFaceOverlayProfile] = [
            "OfficialPome": ExpectedFaceOverlayProfile(
                leftEye: CGPoint(x: 0.461, y: 0.302),
                rightEye: CGPoint(x: 0.635, y: 0.300),
                eyeSize: CGSize(width: 0.078, height: 0.040),
                mouth: CGPoint(x: 0.505, y: 0.347),
                mouthSize: CGSize(width: 0.030, height: 0.007)
            ),
            "OfficialAoi": ExpectedFaceOverlayProfile(
                leftEye: CGPoint(x: 0.398, y: 0.251),
                rightEye: CGPoint(x: 0.588, y: 0.251),
                eyeSize: CGSize(width: 0.086, height: 0.041),
                mouth: CGPoint(x: 0.501, y: 0.291),
                mouthSize: CGSize(width: 0.035, height: 0.007)
            ),
            "OfficialMika": ExpectedFaceOverlayProfile(
                leftEye: CGPoint(x: 0.386, y: 0.260),
                rightEye: CGPoint(x: 0.575, y: 0.259),
                eyeSize: CGSize(width: 0.086, height: 0.046),
                mouth: CGPoint(x: 0.502, y: 0.304),
                mouthSize: CGSize(width: 0.090, height: 0.025)
            ),
            "OfficialHaru": ExpectedFaceOverlayProfile(
                leftEye: CGPoint(x: 0.327, y: 0.260),
                rightEye: CGPoint(x: 0.505, y: 0.259),
                eyeSize: CGSize(width: 0.082, height: 0.039),
                mouth: CGPoint(x: 0.444, y: 0.302),
                mouthSize: CGSize(width: 0.030, height: 0.007)
            )
        ]

        for character in OfficialCharacterCatalog.characters {
            let assetName = try #require(character.assetName)
            let expectedProfile = try #require(expected[assetName])
            let profile = character.faceOverlayProfile

            #expect(isClose(profile.leftEye.x, expectedProfile.leftEye.x))
            #expect(isClose(profile.leftEye.y, expectedProfile.leftEye.y))
            #expect(isClose(profile.rightEye.x, expectedProfile.rightEye.x))
            #expect(isClose(profile.rightEye.y, expectedProfile.rightEye.y))
            #expect(isClose(profile.eyeSize.width, expectedProfile.eyeSize.width))
            #expect(isClose(profile.eyeSize.height, expectedProfile.eyeSize.height))
            #expect(isClose(profile.mouth.x, expectedProfile.mouth.x))
            #expect(isClose(profile.mouth.y, expectedProfile.mouth.y))
            #expect(isClose(profile.mouthSize.width, expectedProfile.mouthSize.width))
            #expect(isClose(profile.mouthSize.height, expectedProfile.mouthSize.height))
        }

        let haruProfile = OfficialCharacterCatalog.character(id: "pome-soda").faceOverlayProfile
        #expect(haruProfile.leftEye.x < 0.35)
        #expect(haruProfile.mouth.x < 0.46)
    }

    @Test func officialSpriteTimelineSelectsStateClips() {
        var listening = MotionParameters(
            state: .listening,
            bodyLift: 0,
            headTilt: 0,
            headBob: 0,
            eyeOpen: 1,
            eyeScale: 1,
            gazeX: 0,
            gazeY: 0,
            mouthOpen: 0.5,
            mouthSlant: 0,
            browLift: 0,
            cheekWarmth: 0.25
        )
        var surprised = MotionParameters(
            state: .surprised,
            bodyLift: 0,
            headTilt: 0,
            headBob: 0,
            eyeOpen: 1,
            eyeScale: 1,
            gazeX: 0,
            gazeY: 0,
            mouthOpen: 0.5,
            mouthSlant: 0,
            browLift: 0,
            cheekWarmth: 0.25
        )

        #expect(OfficialSpriteTimeline.clip(for: .neutral, parameters: .neutral) == .idle)
        #expect(OfficialSpriteTimeline.clip(for: .happy, parameters: .neutral) == .happy)
        #expect(OfficialSpriteTimeline.clip(for: .thinking, parameters: .neutral) == .thinking)
        // `listening`/`surprised` here intentionally leave `isSpeaking == false` (its default) to
        // prove that a high `mouthOpen` alone (ambient chatter) no longer forces the `talk` clip
        // (see `officialSpriteTimelineNeverTalksFromAmbientChatterWithoutSpeaking` below for the
        // full regression coverage of the old bug).
        #expect(OfficialSpriteTimeline.clip(for: .neutral, parameters: listening) != .talk)
        #expect(OfficialSpriteTimeline.clip(for: .neutral, parameters: surprised) == .surprised)
        #expect(!OfficialSpriteClip.talk.frames.isEmpty)

        listening.isSpeaking = true
        #expect(OfficialSpriteTimeline.clip(for: .neutral, parameters: listening) == .talk)
        surprised.isSpeaking = true
        // `surprised` always wins over speaking, matching the pre-existing precedence.
        #expect(OfficialSpriteTimeline.clip(for: .neutral, parameters: surprised) == .surprised)
    }

    @Test func officialSpriteTimelineNeverTalksFromAmbientChatterWithoutSpeaking() {
        // Regression test for the "口が状態やモーションによって移動する" bug: CherryConnection's
        // ambient mouth chatter (ported from `mouthOpen(time:energy:state:)`) can legitimately
        // exceed the old mouthOpen-magnitude thresholds while thinking (resting energy 0.34, max
        // mouthOpen ~0.44) or listening (resting energy 0.72, max mouthOpen ~0.84) without any
        // real speech happening. The clip must stay off `talk` in both cases unless
        // `isSpeaking` is explicitly set.
        var thinking = MotionParameters.neutral
        thinking.state = .thinking

        for mouthOpen in stride(from: 0.0, through: 1.0, by: 0.05) {
            thinking.mouthOpen = mouthOpen
            #expect(OfficialSpriteTimeline.clip(for: .thinking, parameters: thinking) != .talk)
        }

        var listening = MotionParameters.neutral
        listening.state = .listening

        for mouthOpen in stride(from: 0.0, through: 1.0, by: 0.05) {
            listening.mouthOpen = mouthOpen
            #expect(OfficialSpriteTimeline.clip(for: .neutral, parameters: listening) != .talk)
        }

        listening.mouthOpen = 0.9
        listening.isSpeaking = true
        #expect(OfficialSpriteTimeline.clip(for: .neutral, parameters: listening) == .talk)
    }

    @Test func officialSpriteTimelineFullyClosesForcedBlink() {
        var parameters = MotionParameters.neutral
        parameters.eyeOpen = 0

        #expect(OfficialSpriteTimeline.blinkAmount(at: 0, parameters: parameters) == 1)
    }

    @Test func officialSpriteTimelineBlinkAmountHasNoPeriodicComponentOfItsOwn() {
        // Blinking is unified into Cherry Connection's single source of truth: the sprite
        // timeline must only translate the already-blinked `eyeOpen` value into closure amount,
        // never run an independent cycle that could fight with it. With eyeOpen held wide open,
        // blinkAmount should stay at 0 across an entire cycle of the old 4.6s periodic blink,
        // instead of periodically forcing a blink on its own.
        var parameters = MotionParameters.neutral
        parameters.eyeOpen = 1

        for time in stride(from: 0.0, through: 9.2, by: 0.2) {
            #expect(OfficialSpriteTimeline.blinkAmount(at: time, parameters: parameters) == 0)
        }
    }

    @Test func officialSpriteTimelineBlinkAmountTracksEyeOpenProportionally() {
        var parameters = MotionParameters.neutral
        parameters.eyeOpen = 0.11 // halfway to fully closed, within the 0.22 forced-blink band

        let amount = OfficialSpriteTimeline.blinkAmount(at: 3.0, parameters: parameters)

        #expect(abs(amount - 0.5) < 0.01)
    }

    // MARK: - Voice latency tracking

    @Test func voiceLatencyReportOrdersMarksByFixedKindRegardlessOfInsertionOrder() {
        let report = VoiceLatencyReport(marks: [
            VoiceLatencyMark(kind: .ttsRequestStarted, elapsed: 0.20),
            VoiceLatencyMark(kind: .inputFinalized, elapsed: 0.0),
            VoiceLatencyMark(kind: .playbackStarted, elapsed: 0.62),
            VoiceLatencyMark(kind: .llmFirstToken, elapsed: 0.18)
        ])

        #expect(report.orderedMarks.map(\.kind) == [
            .inputFinalized,
            .llmFirstToken,
            .ttsRequestStarted,
            .playbackStarted
        ])
        #expect(report.timeToFirstAudio == 0.62)
    }

    @Test func voiceLatencyReportComputesSegmentDurationsBetweenConsecutiveMarks() {
        let report = VoiceLatencyReport(marks: [
            VoiceLatencyMark(kind: .inputFinalized, elapsed: 0.0),
            VoiceLatencyMark(kind: .llmFirstToken, elapsed: 0.18),
            VoiceLatencyMark(kind: .ttsRequestStarted, elapsed: 0.20),
            VoiceLatencyMark(kind: .ttsResponseReceived, elapsed: 0.55),
            VoiceLatencyMark(kind: .playbackStarted, elapsed: 0.62)
        ])

        let durations = report.segmentDurations()
        #expect(durations.count == 4)
        #expect(durations[0].from == .inputFinalized)
        #expect(durations[0].to == .llmFirstToken)
        #expect(abs(durations[0].duration - 0.18) < 0.0001)
        #expect(abs(durations[2].duration - 0.35) < 0.0001)
        #expect(durations[3].to == .playbackStarted)
    }

    @Test func voiceLatencyReportHandlesMissingMarksGracefully() {
        let empty = VoiceLatencyReport(marks: [])
        #expect(empty.timeToFirstAudio == nil)
        #expect(empty.segmentDurations().isEmpty)
        #expect(empty.summaryLine().contains("n/a"))

        let partial = VoiceLatencyReport(marks: [
            VoiceLatencyMark(kind: .inputFinalized, elapsed: 0.0),
            VoiceLatencyMark(kind: .llmComplete, elapsed: 0.4)
        ])
        #expect(partial.timeToFirstAudio == nil)
        #expect(partial.segmentDurations().count == 1)
    }

    @Test func voiceLatencyTrackerRecordsElapsedTimeRelativeToTurnStart() {
        var currentTime = Date(timeIntervalSince1970: 1_000)
        let tracker = VoiceLatencyTracker(now: { currentTime })

        tracker.startTurn()
        currentTime = currentTime.addingTimeInterval(0.2)
        tracker.record(.llmFirstToken)
        currentTime = currentTime.addingTimeInterval(0.4)
        tracker.record(.playbackStarted)

        let report = tracker.finishAndLog()
        #expect(report.timeToFirstAudio != nil)
        #expect(abs((report.timeToFirstAudio ?? -1) - 0.6) < 0.0001)
    }

    @Test func voiceLatencyTrackerIgnoresMarksRecordedBeforeStartTurn() {
        let tracker = VoiceLatencyTracker()
        tracker.record(.llmFirstToken)
        let report = tracker.finishAndLog()
        #expect(report.orderedMarks.isEmpty)
    }

    // MARK: - Streaming sentence extraction (LLM -> TTS pipelining)

    @Test func streamingSentenceExtractorEmitsSentenceAsSoonAsAnUnambiguousTerminatorArrives() {
        var extractor = OllamaStreamingSentenceExtractor()

        #expect(extractor.append("Hello") == [])
        // The period after a letter (not a digit) is unambiguous, so it is emitted immediately —
        // this is what lets TTS start on the very next event loop tick instead of waiting for the
        // next streamed chunk, minimizing time-to-first-audio.
        #expect(extractor.append(" there.") == ["Hello there."])
        #expect(extractor.append(" Next.") == ["Next."])
    }

    @Test func streamingSentenceExtractorHandlesJapaneseTerminatorsImmediately() {
        var extractor = OllamaStreamingSentenceExtractor()

        // Japanese terminators are unambiguous, so they can be emitted without waiting for a
        // lookahead character (unlike ".", which could be a decimal point).
        let emitted = extractor.append("こんにちは。")
        #expect(emitted == ["こんにちは。"])
    }

    @Test func streamingSentenceExtractorWithholdsAmbiguousDecimalPeriod() {
        var extractor = OllamaStreamingSentenceExtractor()

        #expect(extractor.append("Version 3") == [])
        // "." immediately after a digit, with nothing yet known to follow, is ambiguous (could
        // become "3.14"): must not be emitted as a sentence end yet.
        #expect(extractor.append(".") == [])
        // Once "14 is ready." streams in, the trailing "." after "y" is unambiguous, so the whole
        // sentence (correctly keeping "3.14" intact) is emitted immediately.
        #expect(extractor.append("14 is ready.") == ["Version 3.14 is ready."])
        #expect(extractor.append(" Next.") == ["Next."])
    }

    @Test func streamingSentenceExtractorWithholdsPeriodImmediatelyAfterDigitAtBufferEnd() {
        var extractor = OllamaStreamingSentenceExtractor()

        // A "." right after a digit, sitting at the very end of the buffer, must not be treated
        // as a sentence end — only once we see what follows can we tell it wasn't a decimal point.
        #expect(extractor.append("It costs 5") == [])
        #expect(extractor.append(".") == [])
        // A space (non-digit) after the period disambiguates it as a real sentence end.
        #expect(extractor.append(" Okay") == ["It costs 5."])
    }

    @Test func streamingSentenceExtractorAbsorbsClosingQuotesAfterTerminator() {
        var extractor = OllamaStreamingSentenceExtractor()

        let emitted = extractor.append(#"She said, "Give me a moment." Then she smiled!"#)
        #expect(emitted == [
            #"She said, "Give me a moment.""#,
            "Then she smiled!"
        ])
    }

    @Test func streamingSentenceExtractorFlushRemainderReturnsTrailingIncompleteText() {
        var extractor = OllamaStreamingSentenceExtractor()

        _ = extractor.append("Complete sentence. Trailing clause without punctuation")
        let remainder = extractor.flushRemainder()

        #expect(remainder == "Trailing clause without punctuation")
        #expect(extractor.flushRemainder() == nil)
    }

    @Test func streamingSentenceExtractorNeverEmitsEmptyOrDuplicateSentences() {
        var extractor = OllamaStreamingSentenceExtractor()

        let firstBatch = extractor.append("First.")
        let secondBatch = extractor.append(" Second.")
        #expect(firstBatch == ["First."])
        #expect(secondBatch == ["Second."])
        #expect(extractor.flushRemainder() == nil)
    }

    // MARK: - Speech segmentation: minimized first segment

    @Test func petSpeechSegmenterShrinksOnlyTheFirstSegmentWhenRequested() {
        // Two sentences, each short enough to stay a single segment under the default maximum
        // length, so without shrinking the "first segment" spoken would be the entire first
        // sentence (32 characters) before any audio could start.
        let text = "今日は天気がとても良くて、公園には人がたくさん集まっていました。それでみんなでお弁当を食べました。"

        let baseline = PetSpeechSegmenter.segments(from: text)
        #expect(baseline.count == 2)
        #expect(baseline[0] == "今日は天気がとても良くて、公園には人がたくさん集まっていました。")

        let shrunk = PetSpeechSegmenter.segments(from: text, shrinkFirstSegment: true)

        // Shrinking splits the first baseline segment at its earliest natural pause, so what was
        // one long first segment becomes two short ones spoken back-to-back.
        #expect(shrunk.count == baseline.count + 1)
        #expect(shrunk[0] == "今日は天気がとても良くて、")
        #expect(shrunk[0].count < baseline[0].count)

        // Every later sentence (the second baseline segment) is completely untouched.
        #expect(Array(shrunk.dropFirst(2)) == Array(baseline.dropFirst(1)))

        // Rejoining the shrunk pieces recovers exactly the original first segment, so shrinking
        // never drops or duplicates characters.
        #expect(shrunk[0] + shrunk[1] == baseline[0])
    }

    @Test func petSpeechSegmenterShrinkFirstSegmentLeavesShortFirstSegmentUnchanged() {
        let segments = PetSpeechSegmenter.segments(
            from: "こんにちは。今日は少し考えています！",
            shrinkFirstSegment: true
        )

        #expect(segments == ["こんにちは。", "今日は少し考えています！"])
    }

    @Test func spokenReplySegmentsShrinkOnlyTheFirstSpokenText() {
        // First spoken text: shrunk at its earliest natural pause so playback can begin sooner.
        let first = PetSpeechSegmenter.spokenReplySegments(
            from: "はい、今日はとても天気が良いですね。",
            isFirstSpokenText: true
        )
        #expect(first.first == "はい、")
        #expect(first.count >= 2)

        // The same sentence arriving later in the stream keeps its normal granularity.
        let later = PetSpeechSegmenter.spokenReplySegments(
            from: "はい、今日はとても天気が良いですね。",
            isFirstSpokenText: false
        )
        #expect(later.first != "はい、")
    }

    @Test func spokenReplySegmentsSplitLongStreamedSentencesIntoShortPhrases() {
        // A single long streamed sentence must not become one oversized TTS request: it is
        // re-split with the same tuning as the full-reply path.
        let segments = PetSpeechSegmenter.spokenReplySegments(
            from: "今日は天気がとても良くて、公園には人がたくさん集まっていました。",
            isFirstSpokenText: false
        )
        #expect(segments.count >= 2)
        #expect(segments.allSatisfy { $0.count <= 19 })
    }

    @Test func streamedSentenceSegmentsMatchFullReplySegmentation() {
        // Segmenting sentence-by-sentence (streaming path) must yield exactly the same segments
        // as segmenting the whole reply at once (fallback path), so TTS request sizes and the
        // response reader granularity do not depend on which path was taken.
        let first = "はい、今日はとても天気が良いですね。"
        let second = "公園に行きましょう。"

        let streamed = PetSpeechSegmenter.spokenReplySegments(from: first, isFirstSpokenText: true)
            + PetSpeechSegmenter.spokenReplySegments(from: second, isFirstSpokenText: false)
        let full = PetSpeechSegmenter.spokenReplySegments(from: first + second, isFirstSpokenText: true)

        #expect(streamed == full)
    }

    @Test func petSpeechOutputResplitsStreamedSentencesBeforeQueueing() {
        let output = PetSpeechOutput()
        var completed = false
        output.beginStreaming { completed = true }

        // First streamed sentence: shrunk lead plus the remainder.
        output.appendStreamedSentence("はい、今日はとても天気が良いですね。")
        #expect(output.segments.first == "はい、")
        #expect(output.segments.count >= 2)

        // A later long sentence is re-split too, and is not shrunk at its head.
        let countAfterFirst = output.segments.count
        output.appendStreamedSentence("今日は天気がとても良くて、公園には人がたくさん集まっていました。")
        #expect(output.segments.count >= countAfterFirst + 2)
        #expect(output.segments[countAfterFirst] == "今日は天気がとても良くて、")

        output.stop()
        #expect(!completed)
        #expect(output.segments.isEmpty)
    }

    @Test func petSpeechOutputTreatsURLSessionCancellationAsCancellation() {
        let cancellation = NSError(
            domain: NSURLErrorDomain,
            code: NSURLErrorCancelled
        )

        #expect(PetSpeechOutput.isCancellationError(cancellation))
        #expect(PetSpeechOutput.isCancellationError(CancellationError()))
        #expect(!PetSpeechOutput.isCancellationError(URLError(.timedOut)))
    }

    @Test func petSpeechSegmenterShrinkFirstSegmentIsOptOutByDefault() {
        // A first sentence long enough to have an early comma the shrink logic would use, but
        // omitting `shrinkFirstSegment` must leave existing callers' output unchanged.
        let text = "まず状況を確認して、必要な情報をゆっくり整理して、それから次にできることを考えます。"
        let defaultBehavior = PetSpeechSegmenter.segments(from: text, maximumLength: 80)
        let explicitOptOut = PetSpeechSegmenter.segments(
            from: text,
            maximumLength: 80,
            shrinkFirstSegment: false
        )
        let explicitShrink = PetSpeechSegmenter.segments(
            from: text,
            maximumLength: 80,
            shrinkFirstSegment: true
        )

        #expect(defaultBehavior == explicitOptOut)
        #expect(defaultBehavior != explicitShrink)
        #expect(explicitShrink.first == "まず状況を確認して、")
    }

    private func makeTopRedBottomBlueImage() throws -> NSImage {
        let width = 4
        let height = 4
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                if y < height / 2 {
                    bytes[offset] = 255
                    bytes[offset + 3] = 255
                } else {
                    bytes[offset + 2] = 255
                    bytes[offset + 3] = 255
                }
            }
        }

        let data = Data(bytes)
        let provider = try #require(CGDataProvider(data: data as CFData))
        let cgImage = try #require(CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        ))
        return NSImage(cgImage: cgImage, size: CGSize(width: width, height: height))
    }

    private func makeEraserCoordinateImage() throws -> NSImage {
        let width = 12
        let height = 12
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                let isBorder = x == 0 || y == 0 || x == width - 1 || y == height - 1
                if !isBorder {
                    bytes[offset + 1] = 100
                }
                if (4..<8).contains(x), (2..<4).contains(y) {
                    bytes[offset] = 255
                    bytes[offset + 1] = 255
                    bytes[offset + 2] = 255
                }
                bytes[offset + 3] = 255
            }
        }

        let data = Data(bytes)
        let provider = try #require(CGDataProvider(data: data as CFData))
        let cgImage = try #require(CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        ))
        return NSImage(cgImage: cgImage, size: CGSize(width: width, height: height))
    }

    private struct ExpectedFaceOverlayProfile {
        var leftEye: CGPoint
        var rightEye: CGPoint
        var eyeSize: CGSize
        var mouth: CGPoint
        var mouthSize: CGSize
    }

    private func isClose(_ value: CGFloat, _ expected: CGFloat) -> Bool {
        abs(Double(value - expected)) < 0.0005
    }

    private func sampleCenterPixel(from image: NSImage) -> (red: Double, green: Double, blue: Double)? {
        guard
            let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else {
            return nil
        }

        var bytes = [UInt8](repeating: 0, count: cgImage.width * cgImage.height * 4)
        guard let context = CGContext(
            data: &bytes,
            width: cgImage.width,
            height: cgImage.height,
            bitsPerComponent: 8,
            bytesPerRow: cgImage.width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
        let offset = ((cgImage.height / 2) * cgImage.width + cgImage.width / 2) * 4
        return (
            red: Double(bytes[offset]) / 255,
            green: Double(bytes[offset + 1]) / 255,
            blue: Double(bytes[offset + 2]) / 255
        )
    }

    private func sampleTopOriginPixel(
        from image: NSImage,
        x: Int,
        y: Int
    ) -> (red: Double, green: Double, blue: Double)? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let pixel = cgImage.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else {
            return nil
        }

        var bytes = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(
            data: &bytes,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (
            red: Double(bytes[0]) / 255,
            green: Double(bytes[1]) / 255,
            blue: Double(bytes[2]) / 255
        )
    }

    private static func stubbedURLSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OllamaClientURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    private static func jsonBody(from request: URLRequest) throws -> [String: Any] {
        let data = try #require(Self.httpBodyData(from: request))
        let object = try JSONSerialization.jsonObject(with: data)
        return try #require(object as? [String: Any])
    }

    private static func httpBodyData(from request: URLRequest) -> Data? {
        if let httpBody = request.httpBody {
            return httpBody
        }

        guard let stream = request.httpBodyStream else {
            return nil
        }

        stream.open()
        defer { stream.close() }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else {
                break
            }
            data.append(buffer, count: count)
        }
        return data.isEmpty ? nil : data
    }

}

private enum OllamaClientStubResponse {
    case success(String, statusCode: Int = 200)
    case failure(Error)
}

private final class OllamaClientURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) static var requestsByHost: [String: [URLRequest]] = [:]
    nonisolated(unsafe) static var stubResponsesByHost: [String: [OllamaClientStubResponse]] = [:]

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let host = request.url?.host ?? ""
        guard let response = Self.recordRequestAndPopResponse(request, host: host) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        switch response {
        case let .failure(error):
            client?.urlProtocol(self, didFailWithError: error)
        case let .success(body, statusCode):
            let data = Data(body.utf8)
            let httpResponse = HTTPURLResponse(
                url: request.url ?? URL(string: "http://pomegranate.test")!,
                statusCode: statusCode,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            client?.urlProtocol(self, didReceive: httpResponse, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}

    static func requests(for host: String) -> [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return requestsByHost[host] ?? []
    }

    static func setResponses(_ responses: [OllamaClientStubResponse], for host: String) {
        lock.lock()
        defer { lock.unlock() }
        stubResponsesByHost[host] = responses
    }

    static func reset(host: String) {
        lock.lock()
        defer { lock.unlock() }
        requestsByHost[host] = []
        stubResponsesByHost[host] = []
    }

    private static func recordRequestAndPopResponse(
        _ request: URLRequest,
        host: String
    ) -> OllamaClientStubResponse? {
        lock.lock()
        defer { lock.unlock() }

        requestsByHost[host, default: []].append(request)
        guard var responses = stubResponsesByHost[host], !responses.isEmpty else {
            return nil
        }

        let response = responses.removeFirst()
        stubResponsesByHost[host] = responses
        return response
    }
}

private final class LaMaClientURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var requestValue: URLRequest?
    nonisolated(unsafe) private static var responseData = Data()

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let data = Self.record(request)
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "http://127.0.0.1")!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "image/png"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    static func reset(responseData: Data) {
        lock.lock()
        defer { lock.unlock() }
        requestValue = nil
        self.responseData = responseData
    }

    static func recordedRequest() -> URLRequest? {
        lock.lock()
        defer { lock.unlock() }
        return requestValue
    }

    private static func record(_ request: URLRequest) -> Data {
        lock.lock()
        defer { lock.unlock() }
        requestValue = request
        return responseData
    }
}

// MARK: - Aril Bridge persistence

struct ArilBridgePersistenceTests {
    @Test func faceLandmarkAspectRatioIsScaleInvariant() {
        let small = TrilobiteFaceMetrics.aspectRatio(points: [
            CGPoint(x: 0, y: 0),
            CGPoint(x: 2, y: 0),
            CGPoint(x: 2, y: 1),
            CGPoint(x: 0, y: 1),
        ])
        let large = TrilobiteFaceMetrics.aspectRatio(points: [
            CGPoint(x: 10, y: 20),
            CGPoint(x: 30, y: 20),
            CGPoint(x: 30, y: 30),
            CGPoint(x: 10, y: 30),
        ])
        #expect(abs(small - 0.5) < 0.0001)
        #expect(abs(large - small) < 0.0001)
    }

    @Test func arilsFaceBridgeStaysInsideTheCameraPermissionGate() {
        var snapshot = TrilobiteInputSnapshot.inactive
        snapshot.cameraEnabled = true
        snapshot.faceDetected = true
        snapshot.faceLandmarksAvailable = true
        snapshot.gazeX = 14
        snapshot.gazeY = -9
        snapshot.faceYawDegrees = 12
        snapshot.leftEyeAspectRatio = 0.2
        snapshot.rightEyeAspectRatio = 0.22
        snapshot.mouthAspectRatio = 0.4
        snapshot.faceTrackingConfidence = 0.9

        let denied = TrilobiteArilsFaceBridge.input(from: snapshot)
        #expect(denied.gazeTarget == nil)
        #expect(denied.faceTracking == nil)

        snapshot.cameraPermission = .granted
        let granted = TrilobiteArilsFaceBridge.input(from: snapshot)
        #expect(granted.gazeTarget == SIMD2<Float>(1, -1))
        #expect(granted.faceTracking?.yawDegrees == 12)
        #expect(granted.faceTracking?.confidence == 0.9)
    }

    @Test func savedPetCharacterRoundTripsArilsArchiveData() throws {
        let payload = SavedPetCharacter(
            document: nil,
            imageData: nil,
            officialCharacterID: nil,
            officialExpression: nil,
            arilsArchiveData: Data([1, 2, 3, 4])
        )
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(SavedPetCharacter.self, from: data)
        #expect(decoded.arilsArchiveData == Data([1, 2, 3, 4]))
    }

    @Test func savedPetCharacterDecodesLegacyJSONWithoutArilsField() throws {
        // Pets saved before the Arils integration have no arilsArchiveData key
        // and must keep decoding (and keep using the classic renderer).
        let legacy = Data(#"{"officialCharacterID":"pome"}"#.utf8)
        let decoded = try JSONDecoder().decode(SavedPetCharacter.self, from: legacy)
        #expect(decoded.arilsArchiveData == nil)
        #expect(decoded.qualityArchiveData == nil)
        #expect(decoded.officialCharacterID == "pome")
    }

    @Test func savedPetCharacterRoundTripsQualityArchiveData() throws {
        let payload = SavedPetCharacter(
            document: nil,
            imageData: nil,
            officialCharacterID: nil,
            officialExpression: nil,
            arilsArchiveData: Data([1, 2]),
            qualityArchiveData: Data([9, 8, 7])
        )
        let data = try JSONEncoder().encode(payload)
        let decoded = try JSONDecoder().decode(SavedPetCharacter.self, from: data)
        // Both archives survive independently; the pet prefers quality.
        #expect(decoded.arilsArchiveData == Data([1, 2]))
        #expect(decoded.qualityArchiveData == Data([9, 8, 7]))
    }
}
