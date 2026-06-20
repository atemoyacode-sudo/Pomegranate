import SwiftUI

@main
struct PomegranateApp: App {
    @NSApplicationDelegateAdaptor(PomegranateAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
