import AppKit
import SwiftUI

struct MenuBarView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Relay Companion", systemImage: "bolt.horizontal.circle.fill")
                .font(.headline)
            Text("Relay controls will appear here.")
                .foregroundStyle(.secondary)
            Divider()
            SettingsLink {
                Label("Settings…", systemImage: "gear")
            }
            Button("Quit Relay Companion") {
                NSApplication.shared.terminate(nil)
            }
        }
        .padding()
        .frame(width: 300)
    }
}
