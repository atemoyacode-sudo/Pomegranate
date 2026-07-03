import SwiftUI

/// 公式キャラクターの選択画面。ゲームのキャラクター選択のように、
/// 大きなプレビューへ情報とサムネイル列を重ねる 1 枚構成で、一目で選べるようにする。
struct OfficialCharacterView: View {
    let core: HesitateCore
    let trilobite: TrilobiteEngine
    let palette: PomegranatePalette
    let animationsPaused: Bool
    /// 選択キャラクターのアクセント色を親へ通知し、アンビエント背景の光源色に使う。
    var onAccentChange: ((Color) -> Void)? = nil

    @State private var selectedCharacterID = OfficialCharacterCatalog.characters[0].id
    @State private var selectedExpression: OfficialCharacterExpression = .neutral
    @State private var previewScale = 1.22
    @State private var statusText = ""
    @State private var isVoiceSelectionPresented = false

    var body: some View {
        MotionParameterTimeline(
            core: core,
            trilobite: trilobite,
            isPaused: animationsPaused
        ) { parameters, date in
            ZStack {
                OfficialCharacterRenderer(
                    character: selectedCharacter,
                    expression: selectedExpression,
                    parameters: parameters,
                    displayScale: previewScale,
                    animationDate: date
                )
                .id(selectedCharacterID)
                .transition(.opacity.combined(with: .scale(0.96)))
            }
            .animation(.spring(duration: 0.45), value: selectedCharacterID)
            .padding(.top, 10)
            .padding(.bottom, 128)
            .padding(.trailing, 170)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            onAccentChange?(selectedCharacter.accentColor.color)
        }
        .onChange(of: selectedCharacterID) {
            onAccentChange?(selectedCharacter.accentColor.color)
        }
        .overlay(alignment: .topTrailing) {
            infoBlock
                .padding(14)
        }
        .overlay(alignment: .bottom) {
            bottomControls
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
        }
        .sheet(isPresented: $isVoiceSelectionPresented) {
            VoiceSelectionView(
                officialCharacterID: selectedCharacterID,
                characterName: selectedCharacter.name,
                palette: palette,
                onDismiss: {
                    isVoiceSelectionPresented = false
                }
            )
        }
    }

    private var selectedCharacter: OfficialCharacter {
        OfficialCharacterCatalog.character(id: selectedCharacterID)
    }

    private var infoBlock: some View {
        VStack(alignment: .trailing, spacing: 5) {
            Text(selectedCharacter.presentation.label.uppercased())
                .font(.caption2.monospaced().weight(.semibold))
                .foregroundStyle(selectedCharacter.accentColor.color)
            Text(selectedCharacter.name.uppercased())
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .foregroundStyle(palette.primaryText)
            Text(selectedCharacter.note)
                .font(.caption)
                .foregroundStyle(palette.secondaryText)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 190, alignment: .trailing)

            Picker("Expression", selection: $selectedExpression) {
                ForEach(OfficialCharacterExpression.allCases) { expression in
                    Text(expression.label).tag(expression)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()
            .padding(.top, 6)

            HStack(spacing: 6) {
                Slider(value: $previewScale, in: 0.85...1.55)
                    .controlSize(.mini)
                    .frame(width: 110)
                Text("\(Int(previewScale * 100))%")
                    .font(.caption2.monospaced())
                    .foregroundStyle(palette.secondaryText)
            }
        }
    }

    private var bottomControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(OfficialCharacterCatalog.characters) { character in
                    Button {
                        selectedCharacterID = character.id
                    } label: {
                        OfficialCharacterThumbnail(
                            character: character,
                            isSelected: character.id == selectedCharacterID,
                            palette: palette
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 8) {
                Button {
                    isVoiceSelectionPresented = true
                } label: {
                    Label(
                        PetVoiceSelectionStore.selectedPreset(for: selectedCharacterID).title,
                        systemImage: "waveform"
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    savePet()
                } label: {
                    Label("Save Pet", systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.accent)
                .controlSize(.small)
            }

            if !statusText.isEmpty {
                Text(statusText)
                    .font(.caption2)
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(1)
            }
        }
    }

    private func savePet() {
        do {
            try PetCharacterStore.save(officialCharacterID: selectedCharacterID, expression: selectedExpression)
            statusText = "\(selectedCharacter.name) saved. Double-click a screen edge to call it."
            PomegranatePetController.shared.showPet()
        } catch {
            statusText = "Pet save failed: \(error.localizedDescription)"
        }
    }
}

private struct OfficialCharacterThumbnail: View {
    let character: OfficialCharacter
    let isSelected: Bool
    let palette: PomegranatePalette

    var body: some View {
        VStack(spacing: 2) {
            OfficialCharacterRenderer(character: character, expression: .neutral, parameters: .neutral)
                .frame(width: 52, height: 58)

            Text(character.name)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(
                    isSelected ? character.accentColor.color : palette.secondaryText
                )
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .pomegranateGlassTile(
            palette: palette,
            accentColor: character.accentColor.color,
            isSelected: isSelected
        )
    }
}
