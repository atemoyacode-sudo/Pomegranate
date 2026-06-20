import AppKit

final class PomegranateAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        PomegranatePetController.shared.startEdgeDoubleClickMonitor()
    }
}
