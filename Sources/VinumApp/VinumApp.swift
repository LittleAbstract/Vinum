import SwiftUI
import VinumCore

@MainActor
@main
struct VinumApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var settings = AppSettings()

    var body: some Scene {
        WindowGroup("Vinum") {
            ContentView()
                .environmentObject(model)
                .environmentObject(settings)
                .preferredColorScheme(settings.colorScheme)
                .frame(minWidth: 760, minHeight: 480)
                .onAppear {
                    settings.applyAppearance()
                    model.settings = settings
                }
        }
        Settings {
            SettingsView()
                .environmentObject(model)
                .environmentObject(settings)
        }
    }
}
