import SwiftUI

struct OfficialCharacterView: View {
    let core: HesitateCore
    let trilobite: TrilobiteEngine
    let palette: PomegranatePalette
    let animationsPaused: Bool

    @State private var selectedCharacterID = OfficialCharacterCatalog.characters[0].id
    @State private var selectedExpression: OfficialCharacterExpression = .neutral
    @State private var previewScale = 1.22
    @State private var statusText = "Official characters use sprite clips and cached motion presets."
    @State private var isVoiceSelectionPresented = false

    var body: some View {
        HStack(spacing: 18) {
            previewPanel
            inspectorPanel
        }
        .frame(maxWidth: 980, maxHeight: 620)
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

    private var previewPanel: some View {
        VStack(spacing: 12) {
            ZStack {
                MotionParameterTimeline(
                    core: core,
                    trilobite: trilobite,
                    isPaused: animationsPaused
                ) { parameters, date in
                    OfficialCharacterRenderer(
                        character: selectedCharacter,
                        expression: selectedExpression,
                        parameters: parameters,
                        displayScale: previewScale,
                        animationDate: date
                    )
                    .padding(18)
                }
            }
            .frame(minWidth: 520, minHeight: 520)
            .pomegranateGlassSurface(palette: palette)

            HStack {
                Button {
                    isVoiceSelectionPresented = true
                } label: {
                    Label(
                        PetVoiceSelectionStore.selectedPreset(for: selectedCharacterID).title,
                        systemImage: "waveform"
                    )
                }
                .buttonStyle(.bordered)

                Button {
                    savePet()
                } label: {
                    Label("Save Pet", systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.meterFill)

                Text(statusText)
                    .font(.caption.monospaced())
                    .foregroundStyle(palette.secondaryText)
                    .lineLimit(2)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .pomegranateGlassSurface(
                palette: palette,
                isElevated: false
            )
        }
    }

    private var inspectorPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Official Characters")
                .font(.headline)
            Text("2 feminine / 2 masculine, all-ages companion lineup.")
                .font(.caption)
                .foregroundStyle(palette.secondaryText)

            Picker("Character", selection: $selectedCharacterID) {
                ForEach(OfficialCharacterCatalog.characters) { character in
                    Text(character.name).tag(character.id)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(OfficialCharacterCatalog.characters) { character in
                    Button {
                        selectedCharacterID = character.id
                    } label: {
                        OfficialCharacterCard(
                            character: character,
                            isSelected: character.id == selectedCharacterID,
                            palette: palette
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            Text("Expression")
                .font(.headline)
            Picker("Expression", selection: $selectedExpression) {
                ForEach(OfficialCharacterExpression.allCases) { expression in
                    Text(expression.label).tag(expression)
                }
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Size")
                        .font(.headline)
                    Spacer()
                    Text("\(Int(previewScale * 100))%")
                        .font(.caption.monospaced())
                        .foregroundStyle(palette.secondaryText)
                }
                Slider(value: $previewScale, in: 0.85...1.55)
            }

            Text("Official characters skip per-image rigging. They use cached sprite clips for idle, blink, talk, thinking, surprised, and happy motion, while imported images still use the flexible rigging path.")
                .font(.caption)
                .foregroundStyle(palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()
        }
        .padding(16)
        .frame(width: 300)
        .pomegranateGlassSurface(palette: palette)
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

private struct OfficialCharacterCard: View {
    let character: OfficialCharacter
    let isSelected: Bool
    let palette: PomegranatePalette

    var body: some View {
        VStack(spacing: 6) {
            OfficialCharacterRenderer(character: character, expression: .neutral, parameters: .neutral)
                .frame(width: 76, height: 92)

            Text(character.name)
                .font(.caption.weight(.semibold))
            Text(character.presentation.label)
                .font(.caption2.monospaced())
                .foregroundStyle(character.accentColor.color)
            Text(character.note)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .frame(minHeight: 24)
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .pomegranateGlassTile(
            palette: palette,
            accentColor: character.accentColor.color,
            isSelected: isSelected
        )
    }
}
