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
    @State private var qualityEngine: QualityCharacterEngine?
    @State private var arilsPreviewMode: ArilsPreviewMode = .standard
    @State private var isArilsPreviewOn = false
    @State private var isArilsRigging = false
    @State private var isQualityAutoTurnOn = true
    @State private var arilsCandidates: [RiggingSubjectCandidate] = []
    @State private var isArilsCandidateSelectionPresented = false
    /// The candidate (if any) used to build the current Standard Arils rig
    /// from `image`, reused so the Quality front view separates the same
    /// character out of a multi-subject image.
    @State private var arilsSelectedCandidate: RiggingSubjectCandidate?
    @State private var isQualitySideImporterPresented = false
    @State private var isQualityAssessmentPresented = false
    @State private var qualityAssessment: QualityPairAssessment?
    @State private var qualitySideFileName = "side reference"
    @State private var qualitySideImage: NSImage?
    @State private var qualitySideDirection: QualitySideDirection = .right
    /// The candidate (if any) the user picked to separate the character out
    /// of a multi-subject side reference image.
    @State private var qualitySideCandidate: RiggingSubjectCandidate?
    @State private var qualitySideCandidates: [RiggingSubjectCandidate] = []
    @State private var isQualitySideCandidateSelectionPresented = false
    /// Candidates found in the multi-subject front image when Quality is
    /// started directly (no Standard build picked one yet). Selection lands
    /// in `arilsSelectedCandidate`, shared with the Standard flow because
    /// both describe the same front image.
    @State private var qualityFrontCandidates: [RiggingSubjectCandidate] = []
    @State private var isQualityFrontCandidateSelectionPresented = false

    var body: some View {
        HStack(spacing: 18) {
            editorPanel
            inspectorPanel
        }
        .frame(maxWidth: 980, maxHeight: 620)
        .fileImporter(isPresented: $isRigImporterPresented, allowedContentTypes: [.json]) { result in
            importRig(result)
        }
        .fileImporter(isPresented: $isQualitySideImporterPresented, allowedContentTypes: [.image]) { result in
            importQualitySide(result)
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
        .sheet(isPresented: $isArilsCandidateSelectionPresented) {
            ArilsCandidateSelectionSheet(image: image, candidates: arilsCandidates) { candidate in
                isArilsCandidateSelectionPresented = false
                buildArilsPreview(selecting: candidate)
            }
        }
        .sheet(isPresented: $isQualityFrontCandidateSelectionPresented) {
            ArilsCandidateSelectionSheet(image: image, candidates: qualityFrontCandidates) { candidate in
                isQualityFrontCandidateSelectionPresented = false
                arilsSelectedCandidate = candidate
                continueQualityFlowAfterFrontCandidateSelection()
            }
        }
        .sheet(isPresented: $isQualitySideCandidateSelectionPresented) {
            ArilsCandidateSelectionSheet(image: qualitySideImage, candidates: qualitySideCandidates) { candidate in
                isQualitySideCandidateSelectionPresented = false
                qualitySideCandidate = candidate
                continueQualityAssessmentAfterSideCandidateSelection()
            }
        }
        .sheet(isPresented: $isQualityAssessmentPresented) {
            QualityPairAssessmentSheet(
                assessment: qualityAssessment,
                sideFileName: qualitySideFileName,
                sideDirection: $qualitySideDirection,
                useQuality: buildQualityPreview
            ) {
                isQualityAssessmentPresented = false
            }
        }
    }

    private var editorPanel: some View {
        VStack(spacing: 12) {
            ZStack {
                if isArilsPreviewOn, arilsPreviewMode.isQuality, let qualityEngine {
                    VStack(spacing: 8) {
                        QualityAvatarView(engine: qualityEngine)
                        HStack(spacing: 8) {
                            Toggle("Auto", isOn: $isQualityAutoTurnOn)
                                .toggleStyle(.checkbox)
                                .font(.caption)
                                .help("視線ターゲット(ホバー)に合わせて自動で振り向く")
                                .onChange(of: isQualityAutoTurnOn) { _, isOn in
                                    qualityEngine.automaticTurn = isOn
                                }
                            Text("View")
                                .font(.caption)
                            Slider(
                                value: Binding(
                                    get: { Double(qualityEngine.viewTurn) },
                                    set: { qualityEngine.viewTurn = Float($0) }
                                ),
                                in: -1...1
                            )
                            .frame(maxWidth: 180)
                            .disabled(isQualityAutoTurnOn)
                        }
                        .padding(.bottom, 6)
                    }
                    .padding(16)
                } else if isArilsPreviewOn, let arilsEngine {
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

            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: 10) {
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
                    isQualitySideImporterPresented = true
                } label: {
                    Label("Add Quality View", systemImage: "rectangle.on.rectangle")
                }
                .disabled(image == nil || isArilsRigging)
                .help("Add a profile reference used by both 2D Quality and 3D Quality")

                Picker("Arils mode", selection: $arilsPreviewMode) {
                    Text("Standard").tag(ArilsPreviewMode.standard)
                    Text("2D Quality").tag(ArilsPreviewMode.quality2D)
                    Text("3D Quality").tag(ArilsPreviewMode.quality3D)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 310)
                .onChange(of: arilsPreviewMode) { _, mode in
                    selectArilsPreviewMode(mode)
                }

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
                .fixedSize(horizontal: true, vertical: false)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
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
        qualityEngine = nil
        arilsPreviewMode = .standard
        isArilsPreviewOn = false
        arilsCandidates = []
        arilsSelectedCandidate = nil
        qualityAssessment = nil
        qualitySideImage = nil
        qualitySideCandidate = nil
        qualitySideCandidates = []
        qualityFrontCandidates = []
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
        statusText = "Looking for separate characters…"
        Task { @MainActor in
            do {
                let candidates = try await AutoRigPipeline().subjectCandidates(from: cgImage)
                if candidates.count > 1 {
                    arilsCandidates = candidates
                    statusText = "Choose the character to animate."
                    isArilsCandidateSelectionPresented = true
                    isArilsRigging = false
                } else {
                    isArilsRigging = false
                    buildArilsPreview()
                }
            } catch {
                isArilsRigging = false
                statusText = "Arils rigging failed: \(error)"
            }
        }
    }

    private func buildArilsPreview(selecting candidate: RiggingSubjectCandidate? = nil) {
        guard let image,
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            statusText = "Import an image before building an Arils rig."
            return
        }
        // Remembered so a later Quality build separates the same character
        // out of this (possibly multi-subject) front image.
        arilsSelectedCandidate = candidate
        isArilsRigging = true
        statusText = candidate == nil ? "Arils auto-rigging…" : "Separating the selected character…"
        Task { @MainActor in
            defer { isArilsRigging = false }
            do {
                let pipeline = AutoRigPipeline()
                let avatar: RiggedAvatar
                if let candidate {
                    avatar = try await pipeline.makeAvatar(from: cgImage, selecting: candidate)
                } else {
                    avatar = try await pipeline.makeAvatar(from: cgImage)
                }
                arilsEngine = CharacterEngine(avatar: avatar)
                isArilsPreviewOn = true
                statusText = "Arils preview. Save Pet keeps this engine."
            } catch {
                statusText = "Arils rigging failed: \(error)"
            }
        }
    }

    private func importQualitySide(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            guard url.startAccessingSecurityScopedResource() else {
                statusText = "Could not access the side reference image."
                return
            }
            defer { url.stopAccessingSecurityScopedResource() }
            guard let sideImage = NSImage(contentsOf: url),
                  let frontImage = image,
                  let frontCG = frontImage.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let sideCG = sideImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                statusText = "Could not read the front/profile image pair."
                return
            }
            qualitySideFileName = url.lastPathComponent
            qualitySideImage = sideImage
            // A freshly imported side image invalidates any candidate chosen
            // for the previous one. The front image is unchanged, so any
            // front candidate already picked (Standard build or an earlier
            // Quality run) stays valid.
            qualitySideCandidate = nil
            qualitySideCandidates = []
            qualityFrontCandidates = []
            isArilsRigging = true
            statusText = "Looking for separate characters in the reference pair…"
            Task { @MainActor in
                do {
                    // Quality can start without a Standard build, so the
                    // front image may not have a chosen candidate yet.
                    if arilsSelectedCandidate == nil {
                        let frontCandidates = try await AutoRigPipeline().subjectCandidates(from: frontCG)
                        if frontCandidates.count > 1 {
                            isArilsRigging = false
                            qualityFrontCandidates = frontCandidates
                            statusText = "Choose the character in the front image."
                            isQualityFrontCandidateSelectionPresented = true
                            return
                        }
                    }
                    await checkQualitySideCandidates(sideCG: sideCG)
                } catch {
                    isArilsRigging = false
                    statusText = "2D Quality check failed: \(error)"
                }
            }
        } catch {
            statusText = "2D Quality image import failed: \(error.localizedDescription)"
        }
    }

    /// Continues the Quality flow (side-candidate check, then assessment)
    /// after the user picked the character in the multi-subject front image.
    private func continueQualityFlowAfterFrontCandidateSelection() {
        guard let sideImage = qualitySideImage,
              let sideCG = sideImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            statusText = "Could not read the front/profile image pair."
            return
        }
        isArilsRigging = true
        Task { @MainActor in
            await checkQualitySideCandidates(sideCG: sideCG)
        }
    }

    /// Enumerates separable characters in the side reference: presents the
    /// selection sheet when there are several, otherwise proceeds straight
    /// to the pair assessment. Assumes `isArilsRigging` is already `true`
    /// and clears it (directly or via `runQualityAssessment`) when done.
    private func checkQualitySideCandidates(sideCG: CGImage) async {
        do {
            let candidates = try await AutoRigPipeline().subjectCandidates(from: sideCG)
            if candidates.count > 1 {
                isArilsRigging = false
                qualitySideCandidates = candidates
                statusText = "Choose the character in the side reference."
                isQualitySideCandidateSelectionPresented = true
            } else {
                await runQualityAssessment()
            }
        } catch {
            isArilsRigging = false
            statusText = "2D Quality check failed: \(error)"
        }
    }

    /// Re-enters the Quality assessment flow after the user picked a
    /// candidate from the side-reference multi-subject sheet.
    private func continueQualityAssessmentAfterSideCandidateSelection() {
        isArilsRigging = true
        Task { @MainActor in
            await runQualityAssessment()
        }
    }

    /// Runs `assessQualityPair` using the current `image`/`qualitySideImage`
    /// and the selected front/side candidates. Assumes `isArilsRigging` is
    /// already `true` and clears it when done.
    private func runQualityAssessment() async {
        defer { isArilsRigging = false }
        guard let frontImage = image,
              let sideImage = qualitySideImage,
              let frontCG = frontImage.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let sideCG = sideImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            statusText = "Could not read the front/profile image pair."
            return
        }
        statusText = "Checking the 2D Quality reference pair…"
        do {
            qualityAssessment = try await AutoRigPipeline().assessQualityPair(
                front: frontCG,
                side: sideCG,
                sideFileName: qualitySideFileName,
                frontCandidate: arilsSelectedCandidate,
                sideCandidate: qualitySideCandidate
            )
            isQualityAssessmentPresented = true
            statusText = qualityAssessment?.warnings.isEmpty == true
                ? "2D Quality references look usable."
                : "2D Quality needs review before use."
        } catch {
            statusText = "2D Quality check failed: \(error)"
        }
    }

    private func buildQualityPreview() {
        guard let frontImage = image,
              let sideImage = qualitySideImage,
              let frontCG = frontImage.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let sideCG = sideImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            statusText = "Choose both front and side images before building 2D Quality."
            return
        }
        isQualityAssessmentPresented = false
        isArilsRigging = true
        statusText = "Building Arils-2D-Quality…"
        Task { @MainActor in
            defer { isArilsRigging = false }
            do {
                let archive = try await AutoRigPipeline().makeQualityArchive(
                    front: frontCG,
                    side: sideCG,
                    sideDirection: qualitySideDirection,
                    sideFileName: qualitySideFileName,
                    frontCandidate: arilsSelectedCandidate,
                    sideCandidate: qualitySideCandidate
                )
                qualityEngine = try QualityCharacterEngine(archive: archive)
                arilsPreviewMode = .quality3D
                qualityEngine?.hybrid3DEnabled = true
                isArilsPreviewOn = true
                statusText = archive.assessment.warnings.isEmpty
                    ? "Arils-2D-Quality preview is ready."
                    : "Arils-2D-Quality preview is ready with reference warnings."
            } catch {
                statusText = "Arils-2D-Quality build failed: \(error)"
            }
        }
    }

    private func selectArilsPreviewMode(_ mode: ArilsPreviewMode) {
        switch mode {
        case .standard:
            guard arilsEngine != nil else {
                isArilsPreviewOn = false
                statusText = "Build a Standard Arils rig first."
                return
            }
            isArilsPreviewOn = true
        case .quality2D, .quality3D:
            guard qualityEngine != nil else {
                arilsPreviewMode = .standard
                statusText = "Build a 2D Quality pair first."
                return
            }
            qualityEngine?.hybrid3DEnabled = mode == .quality3D
            isArilsPreviewOn = true
            statusText = mode == .quality3D
                ? "3D Quality: depth turn + profile crossfade."
                : "2D Quality: front/profile crossfade."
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
            // The pet ships with whatever Arils rigs were built for this image:
            // the two-view Quality archive when available (the pet prefers it),
            // the standard archive as fallback, and always the classic
            // RiggedCharacterRenderer document for old-path compatibility.
            let arilsArchiveData = try arilsEngine?.archiveData()
            let qualityArchiveData = try qualityEngine?.archive.data()
            try PetCharacterStore.save(
                image: image,
                document: document,
                arilsArchiveData: arilsArchiveData,
                qualityArchiveData: qualityArchiveData
            )
            isRigApplied = true
            if qualityArchiveData != nil {
                statusText = "Pet saved with the Arils Quality engine (front + side). Double-click a screen edge to call it."
            } else if arilsArchiveData != nil {
                statusText = "Pet saved with the Arils engine. Double-click a screen edge to call it."
            } else {
                statusText = "Pet saved. Double-click a screen edge to call it."
            }
            PomegranatePetController.shared.showPet()
        } catch {
            statusText = "Pet save failed: \(error.localizedDescription)"
        }
    }
}

private struct ArilsCandidateSelectionSheet: View {
    let image: NSImage?
    let candidates: [RiggingSubjectCandidate]
    let select: (RiggingSubjectCandidate) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Choose the character to animate")
                .font(.title3.weight(.semibold))
            Text("Only disconnected foreground regions can be separated. The characters you do not choose will become transparent.")
                .font(.callout)
                .foregroundStyle(.secondary)

            if let image {
                GeometryReader { geometry in
                    let imageSize = image.size
                    let scale = min(geometry.size.width / max(1, imageSize.width), geometry.size.height / max(1, imageSize.height))
                    let contentSize = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
                    let origin = CGPoint(
                        x: (geometry.size.width - contentSize.width) / 2,
                        y: (geometry.size.height - contentSize.height) / 2
                    )
                    ZStack(alignment: .topLeading) {
                        Image(nsImage: image)
                            .resizable()
                            .frame(width: contentSize.width, height: contentSize.height)
                            .position(x: origin.x + contentSize.width / 2, y: origin.y + contentSize.height / 2)
                        ForEach(Array(candidates.enumerated()), id: \.element.id) { index, candidate in
                            let bounds = candidate.normalizedBounds
                            Button { select(candidate) } label: {
                                Text("\(index + 1)")
                                    .font(.headline.monospacedDigit())
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                    .padding(6)
                                    .background(Color.accentColor.opacity(0.18))
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.accentColor, lineWidth: 3))
                            }
                            .buttonStyle(.plain)
                            .frame(width: max(28, bounds.width * contentSize.width), height: max(28, bounds.height * contentSize.height))
                            .position(
                                x: origin.x + (bounds.minX + bounds.width / 2) * contentSize.width,
                                y: origin.y + (bounds.minY + bounds.height / 2) * contentSize.height
                            )
                        }
                    }
                }
                .frame(height: 420)
            }
        }
        .padding(24)
        .frame(width: 620)
    }
}

private struct QualityPairAssessmentSheet: View {
    let assessment: QualityPairAssessment?
    let sideFileName: String
    @Binding var sideDirection: QualitySideDirection
    let useQuality: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Arils-2D-Quality reference check")
                .font(.title3.weight(.semibold))
            Text("正面画像と横向き画像を比較した事前確認です。確率は画像の色・シルエット・顔推定に基づく目安で、人物の同一性を断定するものではありません。")
                .font(.callout)
                .foregroundStyle(.secondary)

            if let assessment {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                    GridRow {
                        Text("同一人物らしさ")
                        Text(percent(assessment.sameCharacterConfidence))
                    }
                    GridRow {
                        Text("顔の読み取り信頼度")
                        Text(percent(assessment.faceReadabilityConfidence))
                    }
                }
                .font(.callout)

                if assessment.warnings.isEmpty {
                    Label("現時点で大きな警告はありません。", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(assessment.warnings.enumerated()), id: \.offset) { _, warning in
                            Label(warning.message, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                    }
                }
            } else {
                Text("評価結果を取得できませんでした。")
                    .foregroundStyle(.secondary)
            }

            Text("横向き参照: \(sideFileName)")
                .font(.caption)
                .foregroundStyle(.secondary)
            Picker("横向きの方向", selection: $sideDirection) {
                Text("Right").tag(QualitySideDirection.right)
                Text("Left").tag(QualitySideDirection.left)
            }
            HStack {
                Spacer()
                Button("Use 2D Quality", action: useQuality)
                    .buttonStyle(.borderedProminent)
                Button("Close", action: dismiss)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 500)
    }

    private func percent(_ value: Float) -> String {
        "\(Int((min(max(value, 0), 1) * 100).rounded()))%"
    }
}

private enum ArilsPreviewMode: Hashable {
    case standard
    case quality2D
    case quality3D

    var isQuality: Bool {
        self == .quality2D || self == .quality3D
    }
}
