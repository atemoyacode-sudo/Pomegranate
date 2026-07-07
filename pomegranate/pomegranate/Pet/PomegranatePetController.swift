import AppKit
import SwiftUI

@MainActor
final class PomegranatePetController {
    static let shared = PomegranatePetController()

    private var petWindow: NSPanel?
    private var localMonitor: Any?
    private var globalMonitor: Any?
    private var lastEdgeDoubleClickAt = Date.distantPast
    private var compactFrameBeforeReader: NSRect?

    private init() {}

    func startEdgeDoubleClickMonitor() {
        guard localMonitor == nil, globalMonitor == nil else {
            return
        }

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.handleMouseDown(event)
            return event
        }

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            Task { @MainActor in
                self?.handleMouseDown(event)
            }
        }
    }

    func showPet() {
        guard let asset = PetCharacterStore.load(), asset.image != nil || asset.officialCharacter != nil else {
            return
        }

        if let petWindow {
            setReaderExpanded(false)
            petWindow.contentView = makeContentView(for: asset)
            petWindow.orderFrontRegardless()
            return
        }

        let panel = PetPanel(
            contentRect: initialFrame(),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.contentView = makeContentView(for: asset)

        petWindow = panel
        panel.orderFrontRegardless()
    }

    func hidePet() {
        petWindow?.close()
        petWindow = nil
        compactFrameBeforeReader = nil
    }

    private func handleMouseDown(_ event: NSEvent) {
        guard event.clickCount == 2, isNearScreenEdge(NSEvent.mouseLocation) else {
            return
        }
        let now = Date()
        guard now.timeIntervalSince(lastEdgeDoubleClickAt) > 0.35 else {
            return
        }
        lastEdgeDoubleClickAt = now

        showPet()
    }

    private func isNearScreenEdge(_ point: NSPoint) -> Bool {
        NSScreen.screens.contains { screen in
            let frame = screen.frame
            let threshold: CGFloat = 18
            let isInsideScreen = frame.contains(point)
            let isNearEdge = abs(point.x - frame.minX) <= threshold
                || abs(frame.maxX - point.x) <= threshold
                || abs(point.y - frame.minY) <= threshold
                || abs(frame.maxY - point.y) <= threshold
            return isInsideScreen && isNearEdge
        }
    }

    private func initialFrame() -> NSRect {
        let size = NSSize(width: 260, height: 340)
        let mouseLocation = NSEvent.mouseLocation
        let visibleFrame = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 80, y: 80, width: 900, height: 700)
        return NSRect(
            x: visibleFrame.maxX - size.width - 28,
            y: visibleFrame.minY + 32,
            width: size.width,
            height: size.height
        )
    }

    private func setReaderExpanded(_ isExpanded: Bool) {
        guard let petWindow else {
            return
        }

        let targetFrame: NSRect
        if isExpanded {
            compactFrameBeforeReader = petWindow.frame
            let screen = NSScreen.screens.first(where: { $0.frame.intersects(petWindow.frame) })
                ?? NSScreen.main
            targetFrame = screen?.frame ?? petWindow.frame
            petWindow.isMovableByWindowBackground = false
        } else {
            targetFrame = compactFrameBeforeReader ?? initialFrame()
            compactFrameBeforeReader = nil
            petWindow.isMovableByWindowBackground = true
        }

        petWindow.setFrame(targetFrame, display: true)
    }

    private func makeContentView(for asset: SavedPetCharacter) -> NSHostingView<PetFloatingView> {
        let hostingView = NSHostingView(
            rootView: PetFloatingView(
                asset: asset,
                onClose: { [weak self] in
                    self?.hidePet()
                },
                onReaderModeChange: { [weak self] isExpanded in
                    self?.setReaderExpanded(isExpanded)
                }
            )
        )
        // The panel owns its compact/full-screen frame. Allowing NSHostingView to
        // resize the window from the root view's intrinsic size can re-enter the
        // AppKit constraint update cycle while the panel frame is changing.
        hostingView.sizingOptions = []
        return hostingView
    }
}

private final class PetPanel: NSPanel {
    override var canBecomeKey: Bool {
        true
    }

    override var canBecomeMain: Bool {
        true
    }
}
