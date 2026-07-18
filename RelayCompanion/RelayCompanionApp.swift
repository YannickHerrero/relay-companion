import SwiftUI

@main
struct RelayCompanionApp: App {
    var body: some Scene {
        MenuBarExtra("Relay Companion", systemImage: "bolt.horizontal.circle") {
            MenuBarView()
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
        }
    }
}
