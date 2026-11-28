import SwiftUI
import VinumCore

@MainActor
@main
struct VinumApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        WindowGroup("Vinum") {
            ContentView()
                .environmentObject(model)
                .frame(minWidth: 760, minHeight: 480)
        }
    }
}
