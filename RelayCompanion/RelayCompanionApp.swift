import ServiceManagement
import SwiftUI

@main
@MainActor
struct RelayCompanionApp: App {
    @StateObject private var controller: RelayController

    init() {
        let controller = RelayController()
        _controller = StateObject(wrappedValue: controller)
        controller.start()
        LoginItemManager.registerWhenInstalled()
    }

    var body: some Scene {
        MenuBarExtra("Relay Companion", systemImage: "bolt.horizontal.circle") {
            MenuBarView()
                .environmentObject(controller)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(controller)
        }
    }
}

enum LoginItemManager {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            if SMAppService.mainApp.status != .enabled {
                try SMAppService.mainApp.register()
            }
        } else if SMAppService.mainApp.status == .enabled {
            try SMAppService.mainApp.unregister()
        }
    }

    static func registerWhenInstalled() {
        guard Bundle.main.bundleURL.path.hasPrefix("/Applications/"),
              ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
        else { return }
        try? setEnabled(true)
    }
}
