import AppKit
import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject private var controller: RelayController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Relay", systemImage: "bolt.horizontal.circle.fill")
                    .font(.headline)
                Spacer()
                StatusBadge(state: controller.snapshot.relayState)
            }

            HStack(spacing: 14) {
                ServiceLabel(title: "Web", online: controller.snapshot.webOnline)
                ServiceLabel(title: "Worker", online: controller.snapshot.workerOnline)
                ServiceLabel(title: "Serve", online: controller.snapshot.serveState == .active)
            }

            if let message = controller.snapshot.operationMessage {
                ProgressView(message)
                    .controlSize(.small)
            } else if let error = controller.snapshot.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(4)
            }

            HStack {
                if controller.snapshot.relayState == .stopped || controller.snapshot.relayState == .buildFailed {
                    Button("Start") { controller.perform(.start) }
                        .disabled(controller.snapshot.relayState.isBusy || !controller.snapshot.buildAvailable)
                } else {
                    Button("Stop") { controller.perform(.stop) }
                        .disabled(controller.snapshot.relayState.isBusy || controller.snapshot.relayState == .unmanaged)
                }
                Button("Rebuild & restart") { controller.perform(.rebuildRestart) }
                    .disabled(controller.snapshot.relayState.isBusy || controller.snapshot.relayState == .unmanaged)
                Spacer()
                Button {
                    controller.perform(.refresh)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh")
            }

            Divider()
            HStack {
                SettingsLink {
                    Label("Settings…", systemImage: "gear")
                }
                Spacer()
                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
        .padding()
        .frame(width: 360)
    }
}

private struct ServiceLabel: View {
    let title: String
    let online: Bool

    var body: some View {
        Label(title, systemImage: "circle.fill")
            .font(.caption)
            .foregroundStyle(online ? .green : .secondary)
    }
}

private struct StatusBadge: View {
    let state: RelayRuntimeState

    var body: some View {
        Text(state.title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.12), in: Capsule())
    }

    private var color: Color {
        switch state {
        case .running: .green
        case .starting, .stopping, .rebuilding, .restarting: .orange
        case .degraded, .buildFailed, .unmanaged: .red
        case .stopped: .secondary
        }
    }
}
