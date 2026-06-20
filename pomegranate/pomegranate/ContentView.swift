import SwiftUI

struct ContentView: View {
    @State private var core = HesitateCore()
    @State private var trilobite = TrilobiteEngine()
    @State private var ollama = OllamaSession()
    @State private var audioInputSettings = AudioInputSettings()
    @State private var neuralSpeechSettings = NeuralSpeechSettings()
    @State private var ollamaPrompt = ""
    @State private var appearance: AppearanceMode = .system
    @State private var experienceMode: ExperienceMode = .prototype
    @State private var isSettingsPresented = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = palette

        VStack(spacing: 22) {
            header(palette)

            Picker("Mode", selection: $experienceMode) {
                ForEach(ExperienceMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 360)

            switch experienceMode {
            case .prototype:
                MotionParameterTimeline(
                    core: core,
                    trilobite: trilobite,
                    isPaused: isSettingsPresented
                ) { parameters, _ in
                    CharacterRenderer(parameters: parameters)
                        .frame(maxWidth: 360)
                }
            case .official:
                OfficialCharacterView(
                    core: core,
                    trilobite: trilobite,
                    palette: palette,
                    animationsPaused: isSettingsPresented
                )
            case .rigging:
                ImageRiggingView(
                    core: core,
                    trilobite: trilobite,
                    palette: palette,
                    animationsPaused: isSettingsPresented
                )
            }

            Picker("Motion State", selection: stateBinding) {
                ForEach(MotionState.allCases) { state in
                    Text(state.label).tag(state)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 360)

            MotionStateReadout(core: core, trilobite: trilobite, palette: palette)
            TrilobiteDebugView(trilobite: trilobite, palette: palette)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(palette.primaryText)
        .background(background(palette))
        .overlay(alignment: .topTrailing) {
            settingsButton(palette)
                .padding(18)
        }
        .preferredColorScheme(appearance.preferredColorScheme)
        .sheet(isPresented: $isSettingsPresented) {
            settingsSheet
                .preferredColorScheme(appearance.preferredColorScheme)
        }
        .onReceive(NotificationCenter.default.publisher(for: .pomegranateSpeechCaptureWillStart)) { _ in
            trilobite.setConversationAudioCaptureActive(true)
        }
        .onReceive(NotificationCenter.default.publisher(for: .pomegranateSpeechCaptureDidStop)) { _ in
            trilobite.setConversationAudioCaptureActive(false)
        }
    }

    private var stateBinding: Binding<MotionState> {
        Binding(
            get: { core.snapshot.state },
            set: { core.request($0) }
        )
    }

    private var resolvedIsDark: Bool {
        switch appearance {
        case .system:
            colorScheme == .dark
        case .light:
            false
        case .dark:
            true
        }
    }

    private var palette: PomegranatePalette {
        PomegranatePalette(isDark: resolvedIsDark)
    }

    private func header(_ palette: PomegranatePalette) -> some View {
        VStack(spacing: 6) {
            Text("Pomegranate")
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .foregroundStyle(palette.primaryText)
            Text("Awkward Engine prototype")
                .font(.callout)
                .foregroundStyle(palette.secondaryText)
        }
        .multilineTextAlignment(.center)
    }

    private func settingsButton(_ palette: PomegranatePalette) -> some View {
        Button {
            isSettingsPresented = true
        } label: {
            Image(systemName: "gearshape.fill")
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 34, height: 34)
        }
        .buttonStyle(.plain)
        .foregroundStyle(palette.primaryText)
        .pomegranateGlassSurface(palette: palette)
        .accessibilityLabel("Settings")
    }

    private var settingsSheet: some View {
        let palette = palette

        return VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Settings")
                    .font(.title2.weight(.semibold))
                Spacer()
                Button {
                    isSettingsPresented = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.plain)
            }

            VStack(alignment: .leading, spacing: 12) {
                Toggle("Camera input", isOn: Binding(
                    get: { trilobite.snapshot.cameraEnabled },
                    set: { trilobite.setCameraEnabled($0) }
                ))
                Text("Permission: \(trilobite.snapshot.cameraPermission.label)")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
            }

            VStack(alignment: .leading, spacing: 12) {
                Toggle("Ambient audio reactions", isOn: Binding(
                    get: { trilobite.snapshot.microphoneEnabled },
                    set: { trilobite.setMicrophoneEnabled($0) }
                ))
                Text("Microphone permission: \(trilobite.snapshot.microphonePermission.label)")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)

                Picker("Voice and reaction microphone", selection: $audioInputSettings.selectedDeviceUID) {
                    ForEach(audioInputSettings.devices) { device in
                        Text(device.name).tag(device.id)
                    }
                }
                .onChange(of: audioInputSettings.selectedDeviceUID) {
                    trilobite.setAudioInputDevice(uid: audioInputSettings.selectedDeviceUID)
                }

                Text("This toggle controls always-on audio-level reactions. Voice chat uses the selected microphone only while the mic button is active.")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)

                HStack(spacing: 10) {
                    AudioLevelMeter(
                        level: trilobite.snapshot.audioLevel,
                        trackColor: palette.meterTrack,
                        fillColor: palette.meterFill
                    )
                    .frame(height: 6)

                    Text(audioInputSettings.selectedDeviceName)
                        .font(.caption.monospaced())
                        .foregroundStyle(palette.secondaryText)
                        .lineLimit(1)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Appearance")
                    .font(.headline)
                Picker("Appearance", selection: $appearance) {
                    ForEach(AppearanceMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.menu)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("Voice output")
                    .font(.headline)
                Picker("English voice", selection: $neuralSpeechSettings.englishEngine) {
                    ForEach(EnglishSpeechEngine.allCases) { engine in
                        Text(engine.label).tag(engine)
                    }
                }
                .pickerStyle(.menu)

                Text(neuralSpeechSettings.englishEngine.detail)
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)

                if neuralSpeechSettings.isPreparingQwen {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Preparing Qwen 0.6B...")
                            .font(.caption)
                            .foregroundStyle(palette.secondaryText)
                    }
                } else if let error = neuralSpeechSettings.preparationError {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(palette.meterFill)
                }
            }

            Divider()

            localAISettings(palette)

            Spacer()
        }
        .padding(24)
        .frame(width: 440, height: 680)
        .foregroundStyle(palette.primaryText)
        .background(background(palette))
        .onAppear {
            trilobite.refreshAuthorizationState()
            audioInputSettings.refresh()
            neuralSpeechSettings.refresh()
        }
    }

    private func localAISettings(_ palette: PomegranatePalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Local AI")
                        .font(.headline)
                    Text("Ollama at \(ollama.endpoint.absoluteString)")
                        .font(.caption.monospaced())
                        .foregroundStyle(palette.secondaryText)
                }

                Spacer()

                HStack(spacing: 6) {
                    Circle()
                        .fill(ollamaStatusColor)
                        .frame(width: 7, height: 7)
                    Text(ollamaStatusLabel)
                        .font(.caption.weight(.semibold))
                }
            }

            HStack {
                Button {
                    Task {
                        await ollama.connect()
                    }
                } label: {
                    Label(
                        ollama.connectionState == .connected ? "Refresh" : "Connect",
                        systemImage: "bolt.horizontal.circle"
                    )
                }
                .disabled(ollama.connectionState == .connecting || ollama.isLoading)

                if ollama.models.isEmpty {
                    Text("Start Ollama and install a model to continue.")
                        .font(.caption)
                        .foregroundStyle(palette.secondaryText)
                } else {
                    Picker("Model", selection: $ollama.selectedModel) {
                        ForEach(ollama.models) { model in
                            Text(model.name).tag(Optional(model.name))
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                }
            }

            HStack {
                TextField("Say something to Pomegranate", text: $ollamaPrompt)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        sendToOllama()
                    }

                Button {
                    sendToOllama()
                } label: {
                    if ollama.isLoading {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "arrow.up")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.meterFill)
                .disabled(
                    ollamaPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        || ollama.selectedModel == nil
                        || ollama.isLoading
                )
                .accessibilityLabel("Send to Ollama")
            }

            if let errorMessage = ollama.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(palette.meterFill)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !ollama.responseText.isEmpty {
                Text(ollama.responseText)
                    .font(.callout)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .pomegranateGlassSurface(
                        palette: palette,
                        isElevated: false
                    )
            }
        }
    }

    private var ollamaStatusLabel: String {
        switch ollama.connectionState {
        case .disconnected:
            "Not connected"
        case .connecting:
            "Connecting"
        case .connected:
            "Connected"
        }
    }

    private var ollamaStatusColor: Color {
        switch ollama.connectionState {
        case .disconnected:
            palette.secondaryText
        case .connecting:
            .orange
        case .connected:
            .green
        }
    }

    private func sendToOllama() {
        let prompt = ollamaPrompt
        ollamaPrompt = ""
        Task {
            await ollama.send(prompt, to: core)
        }
    }

    private func background(_ palette: PomegranatePalette) -> some View {
        ZStack {
            LinearGradient(
                colors: palette.background,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            Circle()
                .fill(palette.meterFill.opacity(resolvedIsDark ? 0.16 : 0.10))
                .frame(width: 420, height: 420)
                .blur(radius: 90)
                .offset(x: -260, y: -220)

            Circle()
                .fill(Color.white.opacity(resolvedIsDark ? 0.05 : 0.30))
                .frame(width: 360, height: 360)
                .blur(radius: 80)
                .offset(x: 300, y: 240)
        }
        .ignoresSafeArea()
    }
}

struct MotionParameterTimeline<Content: View>: View {
    let core: HesitateCore
    let trilobite: TrilobiteEngine
    let isPaused: Bool
    private let content: (MotionParameters, Date) -> Content
    private let connection = CherryConnection()

    init(
        core: HesitateCore,
        trilobite: TrilobiteEngine,
        isPaused: Bool,
        @ViewBuilder content: @escaping (MotionParameters, Date) -> Content
    ) {
        self.core = core
        self.trilobite = trilobite
        self.isPaused = isPaused
        self.content = content
    }

    var body: some View {
        TimelineView(
            .animation(
                minimumInterval: 1.0 / 60.0,
                paused: isPaused
            )
        ) { timeline in
            let parameters = connection.parameters(
                from: core.snapshot,
                trilobite: trilobite.snapshot,
                at: timeline.date
            )
            content(parameters, timeline.date)
        }
    }
}

private struct MotionStateReadout: View {
    let core: HesitateCore
    let trilobite: TrilobiteEngine
    let palette: PomegranatePalette
    private let connection = CherryConnection()
    @State private var values = Values()

    var body: some View {
        HStack(spacing: 12) {
            readoutItem("Core", values.coreState)
            readoutItem("Input", values.inputState)
            readoutItem("Cherry", values.mouthOpen)
            readoutItem("Engine", values.headTilt)
        }
        .font(.caption.monospaced())
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .pomegranateGlassSurface(
            palette: palette,
            isElevated: false
        )
        .task {
            while !Task.isCancelled {
                sample()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func sample() {
        let input = trilobite.snapshot
        let snapshot = core.snapshot
        let parameters = connection.parameters(
            from: snapshot,
            trilobite: input,
            at: .now
        )
        values = Values(
            coreState: snapshot.state.label,
            inputState: input.isListening ? "listening" : "quiet",
            mouthOpen: String(format: "%.2f", parameters.mouthOpen),
            headTilt: String(format: "%.1f", parameters.headTilt)
        )
    }

    private func readoutItem(_ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(title)
                .fontWeight(.semibold)
                .foregroundStyle(palette.secondaryText)
            Text(value)
                .foregroundStyle(palette.primaryText)
        }
        .frame(minWidth: 72)
    }

    private struct Values {
        var coreState = MotionState.idle.label
        var inputState = "quiet"
        var mouthOpen = "0.00"
        var headTilt = "0.0"
    }
}

private struct TrilobiteDebugView: View {
    let trilobite: TrilobiteEngine
    let palette: PomegranatePalette
    @State private var input = TrilobiteInputSnapshot.inactive

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("trilobite Engine")
                    .fontWeight(.semibold)
                Spacer()
                Text(input.microphoneEnabled ? "audio react on" : "audio react off")
                Text(input.cameraEnabled ? "cam on" : "cam off")
            }
            .foregroundStyle(palette.secondaryText)

            AudioLevelMeter(
                level: input.audioLevel,
                trackColor: palette.meterTrack,
                fillColor: palette.meterFill
            )
            .frame(height: 8)

            HStack(spacing: 12) {
                debugItem("audioLevel", String(format: "%.2f", input.audioLevel))
                debugItem("faceDetected", input.faceDetected ? "true" : "false")
                debugItem("gazeX", String(format: "%.1f", input.gazeX))
                debugItem("gazeY", String(format: "%.1f", input.gazeY))
            }
        }
        .font(.caption.monospaced())
        .padding(12)
        .frame(maxWidth: 430)
        .pomegranateGlassSurface(
            palette: palette,
            isElevated: false
        )
        .task {
            while !Task.isCancelled {
                input = trilobite.snapshot
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func debugItem(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .foregroundStyle(palette.secondaryText)
            Text(value)
                .foregroundStyle(palette.primaryText)
        }
        .frame(minWidth: 72, alignment: .leading)
    }
}

private struct AudioLevelMeter: View {
    let level: Double
    let trackColor: Color
    let fillColor: Color

    var body: some View {
        ZStack {
            Capsule()
                .fill(trackColor)
            Capsule()
                .fill(fillColor)
                .scaleEffect(
                    x: min(max(level, 0), 1),
                    y: 1,
                    anchor: .leading
                )
        }
    }
}

private enum ExperienceMode: String, CaseIterable, Identifiable {
    case prototype
    case official
    case rigging

    var id: String { rawValue }

    var label: String {
        switch self {
        case .prototype:
            "Prototype"
        case .official:
            "Official"
        case .rigging:
            "Rigging"
        }
    }
}

private enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system:
            "System"
        case .light:
            "Light"
        case .dark:
            "Dark"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system:
            nil
        case .light:
            .light
        case .dark:
            .dark
        }
    }
}

struct PomegranatePalette {
    let background: [Color]
    let primaryText: Color
    let secondaryText: Color
    let readoutBackground: Color
    let readoutBorder: Color
    let meterTrack: Color
    let meterFill: Color

    init(isDark: Bool) {
        if isDark {
            background = [
                Color(red: 0.08, green: 0.09, blue: 0.11),
                Color(red: 0.12, green: 0.15, blue: 0.14),
                Color(red: 0.18, green: 0.07, blue: 0.10)
            ]
            primaryText = Color(red: 0.98, green: 0.94, blue: 0.91)
            secondaryText = Color(red: 0.78, green: 0.82, blue: 0.78)
            readoutBackground = Color(red: 0.04, green: 0.05, blue: 0.06).opacity(0.76)
            readoutBorder = Color.white.opacity(0.18)
            meterTrack = Color.white.opacity(0.16)
            meterFill = Color(red: 0.95, green: 0.35, blue: 0.42)
        } else {
            background = [
                Color(red: 1.00, green: 0.96, blue: 0.92),
                Color(red: 0.93, green: 0.97, blue: 0.94),
                Color(red: 0.98, green: 0.88, blue: 0.90)
            ]
            primaryText = Color(red: 0.18, green: 0.06, blue: 0.08)
            secondaryText = Color(red: 0.43, green: 0.28, blue: 0.25)
            readoutBackground = Color.white.opacity(0.82)
            readoutBorder = Color(red: 0.58, green: 0.18, blue: 0.23).opacity(0.20)
            meterTrack = Color(red: 0.62, green: 0.25, blue: 0.28).opacity(0.18)
            meterFill = Color(red: 0.78, green: 0.08, blue: 0.18)
        }
    }
}

#Preview {
    ContentView()
}
