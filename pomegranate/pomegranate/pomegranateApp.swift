import SwiftUI

@main
struct PomegranateApp: App {
    @NSApplicationDelegateAdaptor(PomegranateAppDelegate.self) private var appDelegate
    @State private var core = HesitateCore()
    @State private var trilobite = TrilobiteEngine()
    @State private var ollama = OllamaSession()
    @AppStorage("Pomegranate.AppearanceMode")
    private var appearance: AppearanceMode = .system

    var body: some Scene {
        WindowGroup {
            ContentView(core: core, trilobite: trilobite)
                .onAppear {
                    PomegranatePetController.shared.setTrilobiteEngine(trilobite)
                }
        }
        .windowResizability(.contentSize)

        Settings {
            PomegranateSettingsView(core: core, trilobite: trilobite, ollama: ollama)
                .preferredColorScheme(appearance.preferredColorScheme)
        }
    }
}
