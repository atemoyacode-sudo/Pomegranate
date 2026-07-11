import AppKit
import Foundation
import simd

import ArilsCore
import ArilsMotion
import ArilsRig

/// Two-view companion to `CharacterEngine` for Arils-2D-Quality. Standard
/// Arils remains a separate, always available rendering mode.
@MainActor
public final class QualityCharacterEngine {
    public private(set) var archive: QualityAvatarArchive
    public let front: CharacterEngine
    public let side: CharacterEngine

    /// -1...1 view direction. The supplied side image is used only in its
    /// declared direction; the opposite direction stays frontal rather than
    /// silently mirroring asymmetric artwork.
    public var viewTurn: Float = 0 {
        didSet { updateViews() }
    }

    /// When true (the default), `viewTurn` is driven automatically from the
    /// gaze target: the character turns toward a pointer or external gaze
    /// target that moves clearly to the supported side, and eases back to
    /// frontal when it returns to center or disappears (see
    /// `QualityTurnModel` for the dead zone/saturation behavior). Set false
    /// to drive `viewTurn` manually.
    public var automaticTurn = true {
        didSet {
            if automaticTurn != oldValue { updateTurnTimer() }
        }
    }
    /// Chooses the Quality presentation without rebuilding the archive.
    /// `true`: depth-rig small turns then profile crossfade. `false`: classic
    /// front/profile 2D crossfade with the frontal depth rotation held at 0.
    public var hybrid3DEnabled = true {
        didSet {
            archive.preferredPresentationMode = hybrid3DEnabled ? .threeD : .twoD
            updateViews()
        }
    }
    public var isSpeaking = false {
        didSet { front.isSpeaking = isSpeaking; side.isSpeaking = isSpeaking }
    }
    public var energy: Float = 0.5 {
        didSet { front.energy = energy; side.energy = energy }
    }
    public var externalGazeTarget: SIMD2<Float>? {
        didSet { front.externalGazeTarget = externalGazeTarget; side.externalGazeTarget = externalGazeTarget }
    }
    public var onTap: (() -> Void)? {
        didSet { wireTapHandlers() }
    }

    private let containers = NSHashTable<QualityAvatarContainerView>.weakObjects()
    private var turnModel = QualityTurnModel()
    /// `nonisolated(unsafe)`: only written on MainActor; read once in deinit
    /// after all MainActor work has ceased, so the access cannot race.
    private nonisolated(unsafe) var turnTimer: Timer?
    private static let turnTickInterval: TimeInterval = 1.0 / 30.0

    public init(
        archive: QualityAvatarArchive,
        configuration: CharacterEngine.Configuration = .init()
    ) throws {
        self.archive = archive
        self.front = CharacterEngine(avatar: try archive.front.makeAvatar(), configuration: configuration)
        self.side = CharacterEngine(avatar: try archive.side.makeAvatar(), configuration: configuration)
        self.hybrid3DEnabled = archive.preferredPresentationMode == .threeD
        wireTapHandlers()
        updateTurnTimer()
    }

    deinit {
        turnTimer?.invalidate()
    }

    public convenience init(
        archiveData: Data,
        configuration: CharacterEngine.Configuration = .init()
    ) throws {
        try self.init(archive: QualityAvatarArchive(data: archiveData), configuration: configuration)
    }

    public var sideBlend: Float {
        if hybrid3DEnabled {
            return QualityHybridTurnModel.profileBlend(
                viewTurn: viewTurn,
                sideDirection: archive.sideDirection
            )
        }
        let direction: Float = archive.sideDirection == .right ? 1 : -1
        return min(max(viewTurn * direction, 0), 1)
    }

    public func makeView() -> NSView {
        let container = QualityAvatarContainerView(
            frontView: front.makeView(),
            sideView: side.makeView(),
            registration: archive.registration,
            frontImageSize: CGSize(width: archive.front.rig.imageWidth, height: archive.front.rig.imageHeight),
            sideImageSize: CGSize(width: archive.side.rig.imageWidth, height: archive.side.rig.imageHeight)
        )
        containers.add(container)
        container.update(blend: sideBlend)
        return container
    }

    public func pushSpeechSamples(_ samples: [Float], sampleRate: Double) {
        front.pushSpeechSamples(samples, sampleRate: sampleRate)
        side.pushSpeechSamples(samples, sampleRate: sampleRate)
    }

    public func pushSpeechLevel(_ level: Float) {
        front.pushSpeechLevel(level)
        side.pushSpeechLevel(level)
    }

    private func wireTapHandlers() {
        front.onTap = { [weak self] in self?.onTap?() }
        side.onTap = { [weak self] in self?.onTap?() }
    }

    // MARK: - Automatic turning

    private func updateTurnTimer() {
        turnTimer?.invalidate()
        turnTimer = nil
        guard automaticTurn else { return }
        let timer = Timer(timeInterval: Self.turnTickInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated {
                self.tickAutomaticTurn()
            }
        }
        // .common so turning keeps working while menus/scrolling run the loop
        // in a non-default mode.
        RunLoop.main.add(timer, forMode: .common)
        turnTimer = timer
    }

    private func tickAutomaticTurn() {
        // Both views track the pointer (hidden one included), so take whichever
        // engine currently sees a target; external targets are mirrored to both.
        let gaze = front.currentGazeTarget ?? side.currentGazeTarget
        let turn = turnModel.step(
            gazeX: gaze?.x,
            sideDirection: archive.sideDirection,
            deltaTime: Float(Self.turnTickInterval)
        )
        if abs(turn - viewTurn) > 0.0005 {
            viewTurn = turn
        }
    }

    private func updateViews() {
        // The depth rig owns -20...20 degrees. Beyond 0.35 progress it stays
        // at the limit while the supported profile image fades in.
        if hybrid3DEnabled {
            front.viewAngleXOverride = min(max(viewTurn / 0.35, -1), 1) * 20
        } else {
            // v2 uses real rotate3D, so classic 2D mode holds it frontal.
            // Legacy v1 archives retain their motion-generated angleX and
            // perspectiveShift exactly as they behaved before 3D existed.
            front.viewAngleXOverride = front.avatar.rig.formatVersion >= 2 ? 0 : nil
        }
        let blend = sideBlend
        for container in containers.allObjects {
            container.update(blend: blend)
        }
    }
}

private final class QualityAvatarContainerView: NSView {
    private let frontView: NSView
    private let sideView: NSView
    private let registration: QualityViewRegistration
    private let frontImageSize: CGSize
    private let sideImageSize: CGSize

    init(
        frontView: NSView,
        sideView: NSView,
        registration: QualityViewRegistration,
        frontImageSize: CGSize,
        sideImageSize: CGSize
    ) {
        self.frontView = frontView
        self.sideView = sideView
        self.registration = registration
        self.frontImageSize = frontImageSize
        self.sideImageSize = sideImageSize
        super.init(frame: .zero)
        wantsLayer = true
        addSubview(frontView)
        addSubview(sideView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("QualityAvatarContainerView does not support NSCoder") }

    // `registration.frontNeck`/`sideNeck` are normalized image coordinates
    // with Y down; flipping the container to match means subview frames can
    // be reasoned about directly in that same top-left-origin space below.
    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        frontView.frame = bounds
        sideView.frame = QualityRegistrationLayout.sideFrame(
            bounds: bounds,
            frontImageSize: frontImageSize,
            sideImageSize: sideImageSize,
            registration: registration
        )
    }

    func update(blend: Float) {
        let clamped = CGFloat(min(max(blend, 0), 1))
        frontView.alphaValue = 1 - clamped
        sideView.alphaValue = clamped
        needsLayout = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        sideView.alphaValue > 0.5 ? sideView.hitTest(convert(point, to: sideView)) : frontView.hitTest(convert(point, to: frontView))
    }
}
