import AppKit
import SwiftUI

struct PetFloatingView: View {
    let asset: SavedPetCharacter
    let onClose: () -> Void
    let onReaderModeChange: (Bool) -> Void
    private let cachedImage: NSImage?
    private let connection = CherryConnection()
    @State private var voice: PetVoiceConversation
    @State private var isPetTouched = false
    @State private var isReaderExpanded = false
    @State private var messageDraft = ""
    @State private var agentPreferences = PomeAgentPreferenceStore.current
    @FocusState private var isMessageFocused: Bool

    init(
        asset: SavedPetCharacter,
        onClose: @escaping () -> Void,
        onReaderModeChange: @escaping (Bool) -> Void
    ) {
        self.asset = asset
        self.onClose = onClose
        self.onReaderModeChange = onReaderModeChange
        self.cachedImage = asset.image
        self._voice = State(
            initialValue: PetVoiceConversation(
                officialCharacterID: asset.officialCharacterID
            )
        )
    }

    var body: some View {
        Group {
            if isReaderExpanded {
                expandedReader
            } else {
                compactPet
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.clear)
        .onDisappear {
            voice.cancel()
        }
        .onAppear {
            agentPreferences = PomeAgentPreferenceStore.current
        }
        .onChange(of: agentPreferences) {
            PomeAgentPreferenceStore.current = agentPreferences
        }
    }

    private var compactPet: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 6) {
                ZStack(alignment: .top) {
                    TimelineView(.animation) { context in
                        let parameters = petParameters(at: context.date, touched: isPetTouched)

                        if let character = asset.officialCharacter {
                            OfficialCharacterRenderer(
                                character: character,
                                expression: asset.officialExpression ?? .neutral,
                                parameters: parameters,
                                animationDate: context.date
                            )
                            .frame(width: 190, height: 230)
                            .scaleEffect(characterScale, anchor: .bottom)
                            .animation(.spring(response: 0.28, dampingFraction: 0.58), value: characterScale)
                        } else if let image = cachedImage, let document = asset.document {
                            RiggedCharacterRenderer(
                                image: image,
                                document: document,
                                parameters: parameters
                            )
                            .frame(width: 190, height: 230)
                            .scaleEffect(characterScale, anchor: .bottom)
                            .animation(.spring(response: 0.28, dampingFraction: 0.58), value: characterScale)
                        }
                    }

                    if voice.isActive || isPetTouched {
                        Image(systemName: voiceIndicatorSymbol)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(voice.isListening ? Color.red.opacity(0.94) : Color.white.opacity(0.88))
                            .symbolEffect(.pulse, isActive: voice.isActive)
                            .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                            .offset(y: 5)
                            .transition(.opacity.combined(with: .scale(scale: 0.82, anchor: .center)))
                    }
                }
                .frame(width: 210, height: 238)
                .contentShape(Rectangle())
                .onHover { isHovering in
                    withAnimation(.spring(response: 0.26, dampingFraction: 0.62)) {
                        isPetTouched = isHovering
                    }
                }
                .onTapGesture {
                    NSApp.activate(ignoringOtherApps: true)
                    voice.toggle()
                }

                if voice.pendingApproval != nil {
                    approvalPanel(compact: true)
                } else if voice.hasResponse {
                    PetResponseReader(
                        segments: voice.responseSegments,
                        currentIndex: voice.currentResponseSegmentIndex,
                        isSpeaking: voice.isSpeaking,
                        isExpanded: false,
                        onToggleExpanded: toggleReaderMode
                    )
                    .frame(width: 238, height: 82)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .background(RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.50)))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(.white.opacity(0.20), lineWidth: 1))
                    .shadow(color: .black.opacity(0.28), radius: 9, y: 4)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else if isPetTouched || voice.isActive || voice.phase == .failed {
                    HStack(spacing: 7) {
                        Image(systemName: voiceIndicatorSymbol)
                            .foregroundStyle(voice.isListening ? Color.red.opacity(0.92) : Color.white.opacity(0.82))

                        Text(voice.caption)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentTransition(.identity)
                            .animation(nil, value: voice.caption)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(width: 238)
                    .frame(minHeight: 38)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.42)))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.white.opacity(0.20), lineWidth: 1))
                    .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.top, 14)
            .padding(.horizontal, 10)
            .padding(.bottom, 8)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .background(Circle().fill(.black.opacity(0.48)))
            .padding(8)
        }
        .onHover { isHovering in
            withAnimation(.spring(response: 0.26, dampingFraction: 0.62)) {
                isPetTouched = isHovering
            }
        }
    }

    private var expandedReader: some View {
        ZStack {
            Color.black.opacity(0.94)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: voice.isSpeaking ? "speaker.wave.2.fill" : "text.alignleft")
                        .font(.system(size: 17, weight: .semibold))
                    Text("Pomegranate")
                        .font(.headline)
                    Spacer()
                    Text(responseStatusLabel)
                        .font(.caption.monospaced().weight(.semibold))
                        .foregroundStyle(.white.opacity(0.48))
                }
                .foregroundStyle(.white.opacity(0.88))
                .padding(.horizontal, 34)
                .padding(.top, 24)

                PetResponseReader(
                    segments: voice.responseSegments,
                    currentIndex: voice.currentResponseSegmentIndex,
                    isSpeaking: voice.isSpeaking,
                    isExpanded: true,
                    onToggleExpanded: toggleReaderMode
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if voice.pendingApproval != nil {
                    approvalPanel(compact: false)
                }

                generationStatusPanel

                brainSelector
                expandedComposer
            }
            .frame(maxWidth: 920, maxHeight: .infinity)
            .padding(.horizontal, 24)
        }
    }

    @ViewBuilder
    private func approvalPanel(compact: Bool) -> some View {
        if let approval = voice.pendingApproval {
            VStack(alignment: .leading, spacing: compact ? 7 : 10) {
                Label(approval.title, systemImage: "hand.raised.fill")
                    .font(.system(size: compact ? 11 : 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.94))

                if compact {
                    Text(approval.detail)
                        .font(.system(size: 9, weight: .regular, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.64))
                        .lineLimit(3)
                } else {
                    ScrollView {
                        Text(approval.detail)
                            .font(.system(size: 12, weight: .regular, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.64))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 180)
                }

                HStack(spacing: 8) {
                    Button("Deny") {
                        voice.resolvePendingApproval(approved: false)
                    }
                    .buttonStyle(.bordered)

                    if compact {
                        Button("Review details") {
                            toggleReaderMode()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.white.opacity(0.92))
                        .foregroundStyle(.black.opacity(0.88))
                    } else {
                        Button("Allow once") {
                            voice.resolvePendingApproval(approved: true)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.white.opacity(0.92))
                        .foregroundStyle(.black.opacity(0.88))
                    }
                }
                .controlSize(compact ? .mini : .regular)
            }
            .padding(compact ? 9 : 14)
            .frame(width: compact ? 238 : nil, alignment: .leading)
            .frame(maxWidth: compact ? nil : .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: compact ? 10 : 16, style: .continuous))
            .background(RoundedRectangle(cornerRadius: compact ? 10 : 16).fill(Color.orange.opacity(0.14)))
            .overlay(RoundedRectangle(cornerRadius: compact ? 10 : 16).stroke(Color.orange.opacity(0.42), lineWidth: 1))
            .padding(.horizontal, compact ? 0 : 34)
        }
    }

    private var brainSelector: some View {
        HStack(spacing: 10) {
            Label(
                agentPreferences.routingPolicy == .automatic ? "Auto" : "Brain",
                systemImage: agentPreferences.routingPolicy == .automatic ? "wand.and.stars" : "brain.head.profile"
            )
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white.opacity(0.58))

            if agentPreferences.routingPolicy == .manual {
                Picker("Brain", selection: $agentPreferences.selectedBrain) {
                    ForEach(PomeBrain.allCases.filter(\.isImplemented)) { brain in
                        Text(brain.label).tag(brain)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 300)
            } else {
                Text("Pome will keep chat local and call \(agentPreferences.automaticExternalBrain.label) for actions.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.72))
            }

            Spacer()

            Text(voice.activeBrain.shortLabel)
                .font(.caption2.monospaced().weight(.bold))
                .foregroundStyle(.white.opacity(0.54))
        }
        .padding(.horizontal, 34)
    }

    @ViewBuilder
    private var generationStatusPanel: some View {
        if voice.phase == .thinking {
            HStack(alignment: .top, spacing: 12) {
                ProgressView()
                    .controlSize(.small)
                    .tint(.white.opacity(0.86))
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 6) {
                    Text(voice.generationStatus.isEmpty ? "Generating a reply..." : voice.generationStatus)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.90))

                    if !voice.transcript.isEmpty {
                        Text("Sent: \(voice.transcript)")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.62))
                            .lineLimit(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Text("Pome is composing a short answer.")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.42))
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .background(RoundedRectangle(cornerRadius: 16).fill(.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.14), lineWidth: 1))
            .padding(.horizontal, 34)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
        }
    }

    private var expandedComposer: some View {
        HStack(alignment: .bottom, spacing: 10) {
            Button(action: {
                NSApp.activate(ignoringOtherApps: true)
                voice.toggle()
            }) {
                Image(systemName: voice.isListening ? "waveform" : "mic.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .symbolEffect(.pulse, isActive: voice.isListening)
            }
            .buttonStyle(.plain)
            .foregroundStyle(voice.isListening ? Color.red.opacity(0.94) : Color.white.opacity(0.88))
            .background(Circle().fill(voice.isListening ? Color.red.opacity(0.18) : Color.white.opacity(0.08)))
            .overlay(Circle().stroke(.white.opacity(0.16), lineWidth: 1))
            .disabled(voice.phase == .thinking)
            .help(voice.isListening ? "Finish voice message" : "Start voice message")

            TextField("Message Pomegranate", text: $messageDraft, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.94))
                .lineLimit(1...4)
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                .padding(.horizontal, 2)
                .padding(.vertical, 8)
                .focused($isMessageFocused)
                .disabled(!voice.canAcceptTextInput)
                .onSubmit(submitMessageDraft)

            Button(action: composerButtonAction) {
                Image(systemName: composerButtonSymbol)
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .foregroundStyle(composerButtonForeground)
            .background(Circle().fill(composerButtonBackground))
            .overlay(Circle().stroke(.white.opacity(canUseComposerButton ? 0 : 0.14), lineWidth: 1))
            .disabled(!canUseComposerButton)
            .help(voice.canStopResponseGeneration ? "Stop response" : "Send message")
        }
        .padding(8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .background(RoundedRectangle(cornerRadius: 24).fill(.white.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.16), lineWidth: 1))
        .shadow(color: .black.opacity(0.30), radius: 16, y: 8)
        .padding(.horizontal, 34)
        .padding(.bottom, 26)
        .onAppear {
            isMessageFocused = true
        }
    }

    private func toggleReaderMode() {
        withAnimation(.easeInOut(duration: 0.28)) {
            isReaderExpanded.toggle()
        }
        onReaderModeChange(isReaderExpanded)
    }

    private func submitMessageDraft() {
        let prompt = messageDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, voice.canAcceptTextInput else {
            return
        }

        voice.submitText(prompt)
    }

    private func composerButtonAction() {
        if voice.canStopResponseGeneration {
            voice.stopResponseGeneration()
        } else {
            submitMessageDraft()
        }
    }

    private func petParameters(at date: Date, touched: Bool) -> MotionParameters {
        let t = date.timeIntervalSinceReferenceDate
        let blinkPhase = t.truncatingRemainder(dividingBy: 4.4)
        let blink = touched || voice.isListening ? 1.08 : blinkPhase > 4.22 ? 0.12 : 1.0
        let happyBounce = touched ? abs(sin(t * 7.4)) * -5.0 : 0
        var parameters = connection.parameters(from: voice.core.snapshot, at: date)

        parameters.bodyLift += sin(t * 1.45) * 2.6 + happyBounce
        parameters.headTilt += touched ? sin(t * 4.1) * 4.2 : sin(t * 0.72) * 2.8
        parameters.headBob += sin(t * (touched ? 4.8 : 1.85)) * (touched ? 3.2 : 1.8)
        parameters.eyeOpen = min(parameters.eyeOpen, blink)
        parameters.eyeScale = max(parameters.eyeScale, touched ? 1.08 : 1)
        parameters.gazeX += touched ? sin(t * 3.3) * 2.4 : sin(t * 0.55) * 4.2
        parameters.gazeY += touched ? -2.0 + cos(t * 3.8) : cos(t * 0.44) * 2.4

        if voice.isSpeaking {
            parameters.mouthOpen = max(parameters.mouthOpen, 0.18 + abs(sin(t * 8.4)) * 0.48)
        } else if touched {
            parameters.mouthOpen = max(parameters.mouthOpen, 0.22 + max(0, sin(t * 8.0)) * 0.10)
        }

        parameters.mouthSlant += touched ? 0.28 : sin(t * 0.5) * 0.18
        parameters.browLift += touched ? 4.0 : 0.12
        parameters.cheekWarmth = max(parameters.cheekWarmth, touched ? 0.72 : 0.3)
        return parameters
    }

    private var characterScale: CGFloat {
        if voice.isListening {
            return 1.02 + CGFloat(voice.listeningLevel) * 0.06
        }
        return isPetTouched ? 1.045 : 1.0
    }

    private var voiceIndicatorSymbol: String {
        switch voice.phase {
        case .idle:
            "mic.fill"
        case .listening:
            "waveform"
        case .thinking:
            "ellipsis"
        case .speaking:
            "speaker.wave.2.fill"
        case .failed:
            "exclamationmark.triangle.fill"
        }
    }

    private var canSubmitMessage: Bool {
        !messageDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && voice.canAcceptTextInput
    }

    private var canUseComposerButton: Bool {
        voice.canStopResponseGeneration || canSubmitMessage
    }

    private var composerButtonSymbol: String {
        voice.canStopResponseGeneration ? "stop.fill" : "arrow.up"
    }

    private var composerButtonForeground: Color {
        if voice.canStopResponseGeneration {
            return .white.opacity(0.94)
        }
        return canSubmitMessage ? Color.black.opacity(0.88) : Color.white.opacity(0.28)
    }

    private var composerButtonBackground: Color {
        if voice.canStopResponseGeneration {
            return Color.red.opacity(0.72)
        }
        return canSubmitMessage ? Color.white.opacity(0.92) : Color.white.opacity(0.08)
    }

    private var responseStatusLabel: String {
        let emotion = voice.responseEmotion.rawValue.uppercased()
        let intensity = Int((voice.responseEmotionIntensity * 100).rounded())
        let engine = voice.isUsingNeuralVoice ? "NEURAL" : "SYSTEM"
        let brain = voice.activeBrain.shortLabel
        return voice.isSpeaking
            ? "\(brain) · \(engine) · \(emotion) \(intensity)%"
            : "\(brain) · \(emotion) \(intensity)%"
    }
}
