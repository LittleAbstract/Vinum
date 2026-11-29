import SwiftUI
import VinumCore

@MainActor
@main
struct VinumApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    @StateObject private var settings = AppSettings()

    init() {
        // Before the model and settings read UserDefaults: carries settings over a bundle id change.
        AppIdentity.migratePreferencesIfNeeded()
    }

    var body: some Scene {
        // A single-window scene: one main window, so shared sheets (e.g. the Finder Open sheet)
        // show once. Closing it does not quit Vinum (see AppDelegate).
        Window("Vinum", id: "main") {
            ContentView()
                .environmentObject(model)
                .environmentObject(settings)
                .preferredColorScheme(settings.colorScheme)
                .frame(minWidth: 760, minHeight: 480)
                .onAppear {
                    settings.applyAppearance()
                    model.settings = settings
                    appDelegate.model = model
                    // Files opened from Finder before the window existed are handled now.
                    OpenQueue.shared.attach { [model] files in model.requestOpen(files) }
                }
        }
        // Finder open events go to AppDelegate, never to a new window.
        .handlesExternalEvents(matching: [])
        .commands {
            CommandGroup(after: .appInfo) {
                LicensesCommand()
            }
        }
        Settings {
            SettingsView()
                .environmentObject(model)
                .environmentObject(settings)
        }
        Window("Licenses", id: "licenses") {
            LicensesView()
                .preferredColorScheme(settings.colorScheme)
        }
        .defaultSize(width: 640, height: 680)
        // Without this, SwiftUI opens the Licenses window for Finder open events.
        .handlesExternalEvents(matching: [])
    }
}
