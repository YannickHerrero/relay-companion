import SwiftUI

struct SettingsView: View {
    var body: some View {
        Form {
            LabeledContent("Relay repository", value: "~/dev/relay")
            Text("Relay Companion is ready for configuration.")
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 220)
    }
}
