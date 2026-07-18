import AppKit
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var controller: RelayController
    @State private var repositoryPath = ""
    @State private var launchAtLogin = false
    @State private var loginItemError: String?

    var body: some View {
        Form {
            Section("Relay") {
                HStack {
                    TextField("Repository", text: $repositoryPath)
                        .textFieldStyle(.roundedBorder)
                    Button("Choose…", action: chooseRepository)
                    Button("Save") {
                        controller.setRepositoryPath(repositoryPath)
                    }
                    .disabled(repositoryPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Text("The directory must contain Relay's Makefile and lifecycle scripts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Startup") {
                Toggle("Launch Relay Companion at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        updateLaunchAtLogin(enabled)
                    }
                if let loginItemError {
                    Text(loginItemError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Section("Status") {
                LabeledContent("Relay", value: controller.snapshot.relayState.title)
                LabeledContent("Last refreshed") {
                    Text(controller.snapshot.updatedAt, style: .relative)
                }
                Text("Command output: ~/.relay/logs/companion-last-command.log")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 620, height: 360)
        .onAppear {
            repositoryPath = controller.repositoryPath
            launchAtLogin = LoginItemManager.isEnabled
        }
    }

    private func chooseRepository() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: NSString(string: repositoryPath).expandingTildeInPath)
        if panel.runModal() == .OK, let url = panel.url {
            repositoryPath = url.path
        }
    }

    private func updateLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItemManager.setEnabled(enabled)
            launchAtLogin = LoginItemManager.isEnabled
            loginItemError = nil
        } catch {
            launchAtLogin = LoginItemManager.isEnabled
            loginItemError = error.localizedDescription
        }
    }
}
