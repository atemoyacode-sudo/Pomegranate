import AppKit
import Arils
import SwiftUI
import UniformTypeIdentifiers

struct ImageRiggingView: View {
    let core: HesitateCore
    let trilobite: TrilobiteEngine
    let palette: PomegranatePalette
    let animationsPaused: Bool

    @State private var image: NSImage?
    @State private var document: RigDocument?
    @State private var selectedPartID: RigPart.ID?
    @State private var isRigImporterPresented = false
    @State private var isVoiceSelectionPresented = false
    @State private var isImageDropTargeted = false
    @State private var isImageAreaActive = false
    @State private var isRigApplied = false
    @State private var statusText = "Import an illustration to create a starter rig."
    @State private var arilsEngine: CharacterEngine?
    @State private var isArilsPreviewOn = false
    @State private var isArilsRigging = false

    var body: some View {
        HStack(spacing: 18) {
            editorPanel
            inspectorPanel
        }
        .frame(maxWidth: 980, maxHeight: 620)
        .fileImporter(isPresented: $isRigImporterPresented, allowedContentTypes: [.json]) { result in
            importRig(result)
        }
        .sheet(isPresented: $isVoiceSelectionPresented) {
            VoiceSelectionView(
                officialCharacterID: nil,
                characterName: document?.imageName ?? "Imported character",
                palette: palette,
                refreshPetOnApply: false,
                onDismiss: {
                    isVoiceSelectionPresented = false
                }
            )
        }
    }

    private var editorPanel: some View {
        VStack(spacing: 12) {
            ZStack {
                if isArilsPreviewOn, let arilsEngine {
                    // Arils runs its own display loop; the classic preview
                    // stack (image + overlay + renderer) is fully replaced.
                    AvatarView(engine: arilsEngine)
                        .padding(16)
                } else if let image, let document {
                    ZStack {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .opacity(isRigApplied ? 0.38 : 0.82)
                        if isRigApplied {
                            MotionParameterTimeline(
                                core: core,
                                trilobite: trilobite,
                                isPaused: animationsPaused
                            ) { parameters, _ in
                                RiggedCharacterRenderer(
                                    image: image,
                                    document: document,
                                    parameters: isImageAreaActive ? .neutral : parameters
                                )
                                .opacity(isImageAreaActive ? 0.72 : 0.96)
                            }
                        }
                        if !isRigApplied {
                            PartSelectionOverlay(document: documentBinding, selectedPartID: $selectedPartID)
                        }
                    }
                    .padding(16)
                } else {
                    VStack(spacing: 12) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 42))
                        Text("Image Rigging")
                            .font(.title2.weight(.semibold))
                        Text(statusText)
                            .font(.callout)
                            .foregroundStyle(palette.secondaryText)
                    }
                }
            }
            .frame(minWidth: 520, minHeight: 520)
            .pomegranateGlassSurface(
                palette: palette,
                borderColor: isImageDropTargeted ? palette.meterFill : nil,
                borderWidth: isImageDropTargeted ? 2 : 1
            )
            .contentShape(Rectangle())
            .onHover { isHovering in
                isImageAreaActive = isHovering
            }
            .onDrop(
                of: [.fileURL, .image],
                isTargeted: $isImageDropTargeted,
                perform: handleImageDrop
            )

            HStack {
                Button {
                    openImagePanel()
                } label: {
                    Label("Import Image", systemImage: "photo")
                }

                Button {
                    isRigImporterPresented = true
                } label: {
                    Label("Load JSON", systemImage: "doc")
                }

                Button {
                    saveRig()
                } label: {
                    Label("Save JSON", systemImage: "square.and.arrow.down")
                }
                .disabled(document == nil)

                Button {
                    isRigApplied.toggle()
                    statusText = isRigApplied ? "Rig applied." : "Editing ranges."
                } label: {
                    Label(isRigApplied ? "Edit Ranges" : "Apply Rig", systemImage: isRigApplied ? "slider.horizontal.3" : "play.fill")
                }
                .disabled(document == nil)

                Button {
                    toggleArilsPreview()
                } label: {
                    if isArilsRigging {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Label("Arils", systemImage: isArilsPreviewOn ? "wand.and.stars.inverse" : "wand.and.stars")
                    }
                }
                .disabled(image == nil || isArilsRigging)
                .help(isArilsPreviewOn
                    ? "Back to the classic rig preview"
                    : "Auto-rig with the Arils engine and preview (hover: gaze, drag the head: pet)")

                Button {
                    isVoiceSelectionPresented = true
                } label: {
                    Label("Voice", systemImage: "person.wave.2")
                }
                .disabled(image == nil || document == nil)
                .help("Choose the imported character's voice and personality")

                Button {
                    savePet()
                } label: {
                    Label("Save Pet", systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
                .tint(palette.meterFill)
                .disabled(image == nil || document == nil)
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
        VStack(alignment: .leading, spacing: 14) {
            Text("Rig Parts")
                .font(.headline)

            if let document {
                Picker("Part", selection: selectedPartBinding(document: document)) {
                    ForEach(document.parts) { part in
                        Text(part.kind.label).tag(Optional(part.id))
                    }
                }
                .labelsHidden()

                if let selectedPart {
                    partInspector(selectedPart)
                }

                Divider()

                Text("Layers are cut from the selected image at render time. JSON stores rectangles, shapes, anchors, and ordering.")
                    .font(.caption)
                    .foregroundStyle(palette.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("No rig document yet.")
                    .foregroundStyle(palette.secondaryText)
            }

            Spacer()

            Text(statusText)
                .font(.caption.monospaced())
                .foregroundStyle(palette.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 300)
        .pomegranateGlassSurface(palette: palette)
    }

    private func partInspector(_ part: RigPart) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(part.kind.label)
                .font(.title3.weight(.semibold))

            Picker("Shape", selection: selectedShapeBinding(for: part.id)) {
                ForEach(RigPartShape.allCases) { shape in
                    Text(shape.rawValue).tag(shape)
                }
            }
            .pickerStyle(.segmented)

            VStack(alignment: .leading) {
                Text("Anchor X")
                Slider(value: selectedAnchorBinding(for: part.id, axis: .x), in: 0...1)
                Text("Anchor Y")
                Slider(value: selectedAnchorBinding(for: part.id, axis: .y), in: 0...1)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("rect x \(part.normalizedRect.minX, format: .number.precision(.fractionLength(2)))")
                Text("rect y \(part.normalizedRect.minY, format: .number.precision(.fractionLength(2)))")
                Text("size \(part.normalizedRect.width, format: .number.precision(.fractionLength(2))) x \(part.normalizedRect.height, format: .number.precision(.fractionLength(2)))")
            }
            .font(.caption.monospaced())
            .foregroundStyle(palette.secondaryText)
        }
    }

    private var documentBinding: Binding<RigDocument> {
        Binding(
            get: { document ?? RigDocument.starter(imageName: nil, imageSize: CGSize(width: 1, height: 1)) },
            set: { document = $0 }
        )
    }

    private var selectedPart: RigPart? {
        guard let selectedPartID else {
            return document?.parts.first
        }
        return document?.parts.first(where: { $0.id == selectedPartID })
    }

    private func selectedPartBinding(document: RigDocument) -> Binding<RigPart.ID?> {
        Binding(
            get: { selectedPartID ?? document.parts.first?.id },
            set: { selectedPartID = $0 }
        )
    }

    private func selectedShapeBinding(for id: RigPart.ID) -> Binding<RigPartShape> {
        Binding(
            get: { selectedPart?.shape ?? .rectangle },
            set: { newShape in
                updatePart(id) { part in
                    part.shape = newShape
                }
            }
        )
    }

    private enum AnchorAxis {
        case x
        case y
    }

    private func selectedAnchorBinding(for id: RigPart.ID, axis: AnchorAxis) -> Binding<Double> {
        Binding(
            get: {
                guard let part = document?.parts.first(where: { $0.id == id }) else {
                    return 0.5
                }
                return axis == .x ? part.anchorPoint.x : part.anchorPoint.y
            },
            set: { value in
                updatePart(id) { part in
                    if axis == .x {
                        part.anchorPoint.x = value
                    } else {
                        part.anchorPoint.y = value
                    }
                }
            }
        )
    }

    private func updatePart(_ id: RigPart.ID, _ update: (inout RigPart) -> Void) {
        guard var current = document, let index = current.parts.firstIndex(where: { $0.id == id }) else {
            return
        }
        update(&current.parts[index])
        document = current
        isRigApplied = false
    }

    private func openImagePanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true

        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }

        importImage(url)
    }

    private func handleImageDrop(_ providers: [NSItemProvider]) -> Bool {
        if let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, error in
                guard let data,
                      let url = NSURL(absoluteURLWithDataRepresentation: data, relativeTo: nil) as URL? else {
                    Task { @MainActor in
                        statusText = "Image drop failed: \(error?.localizedDescription ?? "No file URL.")"
                    }
                    return
                }

                Task { @MainActor in
                    importImage(url)
                }
            }
            return true
        }

        if let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, error in
                guard let data, let droppedImage = NSImage(data: data) else {
                    Task { @MainActor in
                        statusText = "Image drop failed: \(error?.localizedDescription ?? "No image data.")"
                    }
                    return
                }

                Task { @MainActor in
                    importImageData(droppedImage, imageName: nil)
                }
            }
            return true
        }

        statusText = "Drop a PNG, JPEG, or other image file."
        return false
    }

    private func importImage(_ url: URL) {
        do {
            let didStartAccessing = url.startAccessingSecurityScopedResource()
            defer {
                if didStartAccessing {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            let data = try Data(contentsOf: url)
            guard let importedImage = NSImage(data: data) else {
                statusText = "Could not read that image."
                return
            }

            importImageData(importedImage, imageName: url.lastPathComponent)
        } catch {
            statusText = "Image import failed: \(error.localizedDescription)"
        }
    }

    private func importImageData(_ importedImage: NSImage, imageName: String?) {
        image = importedImage
        document = RigDocument.starter(imageName: imageName, imageSize: importedImage.size)
        selectedPartID = document?.parts.first(where: { $0.kind == .head })?.id
        isRigApplied = false
        // A new image invalidates any previously built Arils rig.
        arilsEngine = nil
        isArilsPreviewOn = false
        statusText = "Starter rig created."
    }

    private func toggleArilsPreview() {
        if isArilsPreviewOn {
            isArilsPreviewOn = false
            statusText = "Back to the classic rig preview."
            return
        }
        if arilsEngine != nil {
            isArilsPreviewOn = true
            statusText = "Arils preview. Save Pet keeps this engine."
            return
        }
        guard let image,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            statusText = "Import an image before building an Arils rig."
            return
        }
        isArilsRigging = true
        statusText = "Arils auto-rigging…"
        Task { @MainActor in
            defer { isArilsRigging = false }
            do {
                arilsEngine = try await CharacterEngine.make(image: cgImage)
                isArilsPreviewOn = true
                statusText = "Arils preview. Save Pet keeps this engine."
            } catch {
                statusText = "Arils rigging failed: \(error)"
            }
        }
    }

    private func importRig(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            guard url.startAccessingSecurityScopedResource() else {
                statusText = "Could not access the selected JSON."
                return
            }
            defer { url.stopAccessingSecurityScopedResource() }

            let data = try Data(contentsOf: url)
            document = try RigDocument.decodeJSON(data)
            selectedPartID = document?.parts.first?.id
            isRigApplied = false
            statusText = "Loaded rig JSON. Re-import the matching image if needed."
        } catch {
            statusText = "JSON load failed: \(error.localizedDescription)"
        }
    }

    private func saveRig() {
        guard let document else {
            return
        }

        do {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = "PomegranateRig.json"
            guard panel.runModal() == .OK, let url = panel.url else {
                return
            }
            try document.encodedJSON().write(to: url)
            statusText = "Saved \(url.lastPathComponent)."
        } catch {
            statusText = "JSON save failed: \(error.localizedDescription)"
        }
    }

    private func savePet() {
        guard let image, let document else {
            return
        }

        do {
            // If an Arils rig was built for this image, the pet ships with it
            // and renders through the Arils engine; otherwise the classic
            // RiggedCharacterRenderer path is saved unchanged.
            let arilsArchiveData = try arilsEngine?.archiveData()
            try PetCharacterStore.save(image: image, document: document, arilsArchiveData: arilsArchiveData)
            isRigApplied = true
            statusText = arilsArchiveData != nil
                ? "Pet saved with the Arils engine. Double-click a screen edge to call it."
                : "Pet saved. Double-click a screen edge to call it."
            PomegranatePetController.shared.showPet()
        } catch {
            statusText = "Pet save failed: \(error.localizedDescription)"
        }
    }
}
