import AppKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

import Arils

/// Standalone playground for the engine: `swift run arils-demo`, then drop a
/// character image on the window. Hover to be watched, drag on the head to
/// pet, toggle speech, or play an audio file for real lip sync.
@main
struct ArilsDemoApp: App {
    init() {
        // `swift run` executables have no app bundle; opt into a real UI app.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup("Arils Demo") {
            DemoRootView()
                .frame(minWidth: 640, minHeight: 560)
        }
    }
}

struct DemoRootView: View {
    @State private var engine: CharacterEngine?
    @State private var statusMessage = "キャラクター画像をここにドロップしてください"
    @State private var isRigging = false
    @State private var isSpeaking = false
    @State private var energy: Float = 0.5
    @State private var audioPlayer = DemoAudioPlayer()

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if let engine {
                    AvatarView(engine: engine)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 44))
                            .foregroundStyle(.secondary)
                        Text(statusMessage)
                            .foregroundStyle(.secondary)
                        if isRigging {
                            ProgressView()
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                handleDrop(providers)
            }

            Divider()

            controls
                .padding(12)
        }
    }

    private var controls: some View {
        HStack(spacing: 16) {
            Toggle("Speak (procedural)", isOn: $isSpeaking)
                .onChange(of: isSpeaking) { _, speaking in
                    engine?.isSpeaking = speaking
                    if !speaking { audioPlayer.stop() }
                }
                .disabled(engine == nil)

            Button("Play audio…") {
                playAudioFile()
            }
            .disabled(engine == nil)

            Button("くしゃみ") {
                engine?.triggerSneeze()
            }
            .disabled(engine == nil)

            HStack(spacing: 6) {
                Text("Energy")
                Slider(value: $energy, in: 0...1)
                    .frame(width: 140)
                    .onChange(of: energy) { _, value in
                        engine?.energy = value
                    }
            }
            .disabled(engine == nil)

            Spacer()

            Text("hover: 視線 / 頭をドラッグ: なでる")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            Task { @MainActor in
                await loadImage(at: url)
            }
        }
        return true
    }

    @MainActor
    private func loadImage(at url: URL) async {
        guard let nsImage = NSImage(contentsOf: url),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            statusMessage = "画像を読み込めませんでした: \(url.lastPathComponent)"
            return
        }
        isRigging = true
        statusMessage = "自動リギング中…"
        do {
            let newEngine = try await CharacterEngine.make(image: cgImage)
            newEngine.isSpeaking = isSpeaking
            newEngine.energy = energy
            engine = newEngine
        } catch {
            statusMessage = "リギングに失敗しました: \(error)"
        }
        isRigging = false
    }

    private func playAudioFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, let engine else { return }
        isSpeaking = true
        engine.isSpeaking = true
        audioPlayer.play(url: url, engine: engine) {
            Task { @MainActor in
                isSpeaking = false
                engine.isSpeaking = false
            }
        }
    }
}

/// Plays an audio file through AVAudioEngine with a tap on the output, feeding
/// the samples into the character's lip-sync analyzer — the same wiring a host
/// app (Pomegranate) would use for TTS playback.
@MainActor
final class DemoAudioPlayer {
    private var audioEngine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?

    func play(url: URL, engine: CharacterEngine, completion: @escaping @Sendable () -> Void) {
        stop()
        guard let file = try? AVAudioFile(forReading: url) else {
            completion()
            return
        }
        let audioEngine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        audioEngine.attach(player)
        audioEngine.connect(player, to: audioEngine.mainMixerNode, format: file.processingFormat)

        audioEngine.mainMixerNode.installTap(
            onBus: 0,
            bufferSize: 1024,
            format: nil
        ) { buffer, _ in
            guard let channel = buffer.floatChannelData?[0] else { return }
            let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
            engine.pushSpeechSamples(samples, sampleRate: buffer.format.sampleRate)
        }

        do {
            try audioEngine.start()
        } catch {
            completion()
            return
        }
        player.scheduleFile(file, at: nil) {
            completion()
        }
        player.play()
        self.audioEngine = audioEngine
        self.playerNode = player
    }

    func stop() {
        playerNode?.stop()
        audioEngine?.mainMixerNode.removeTap(onBus: 0)
        audioEngine?.stop()
        playerNode = nil
        audioEngine = nil
    }
}
