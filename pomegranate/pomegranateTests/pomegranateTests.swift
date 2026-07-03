import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import pomegranate

@MainActor
struct pomegranateTests {

    @Test func cherryConnectionDelaysMotionAfterStateChange() async throws {
        let core = HesitateCore()
        core.request(.surprised)

        let connection = CherryConnection()
        let immediate = connection.parameters(from: core.snapshot, at: core.snapshot.requestedAt)
        let settled = connection.parameters(from: core.snapshot, at: core.snapshot.requestedAt.addingTimeInterval(1.0))

        #expect(immediate.mouthOpen < settled.mouthOpen)
        #expect(settled.state == .surprised)
    }

    @Test func manualAndAutomaticBrainRoutingStayExplicit() {
        let manual = PomeAgentPreferences(
            routingPolicy: .manual,
            selectedBrain: .codex,
            automaticExternalBrain: .codex,
            codexServerURL: "ws://127.0.0.1:4500",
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
    }

    @Test func unimplementedManualProviderFallsBackOnDevice() {
        let preferences = PomeAgentPreferences(
            routingPolicy: .manual,
            selectedBrain: .claudeCode,
            automaticExternalBrain: .antigravity,
            codexServerURL: "ws://127.0.0.1:4500",
            workspacePath: ""
        )

        #expect(preferences.resolvedBrain(for: "anything") == .onDevice)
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

    @Test func neuralSpeechRoutesJapaneseAndEnglishByPreference() {
        #expect(
            NeuralSpeechClient.modelName(for: "こんにちは", englishEngine: .system)
                == NeuralSpeechClient.irodoriModel
        )
        #expect(
            NeuralSpeechClient.modelName(for: "Hello", englishEngine: .system) == nil
        )
        #expect(
            NeuralSpeechClient.modelName(for: "Hello", englishEngine: .qwen)
                == NeuralSpeechClient.qwenEnglishModel
        )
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
        let listening = MotionParameters(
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
        let surprised = MotionParameters(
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
        #expect(OfficialSpriteTimeline.clip(for: .neutral, parameters: listening) == .talk)
        #expect(OfficialSpriteTimeline.clip(for: .neutral, parameters: surprised) == .surprised)
        #expect(!OfficialSpriteClip.talk.frames.isEmpty)
    }

    @Test func officialSpriteTimelineFullyClosesForcedBlink() {
        var parameters = MotionParameters.neutral
        parameters.eyeOpen = 0

        #expect(OfficialSpriteTimeline.blinkAmount(at: 0, parameters: parameters) == 1)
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
