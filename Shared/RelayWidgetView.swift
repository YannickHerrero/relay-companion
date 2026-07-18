import SwiftUI
import WidgetKit

struct RelayWidgetView: View {
    let snapshot: CompanionSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Label("Relay", systemImage: "bolt.horizontal.circle.fill")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer()
                Circle()
                    .fill(statusColor)
                    .frame(width: 7, height: 7)
                Text(snapshot.relayState.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }

            HStack(spacing: 12) {
                ServiceDot(title: "Web", online: snapshot.webOnline)
                ServiceDot(title: "Worker", online: snapshot.workerOnline)
                ServiceDot(title: "Tailscale", online: snapshot.serveState == .active)
                ServiceDot(title: "Codex", online: snapshot.codexAuthenticated == true)
                Spacer(minLength: 0)
            }

            if let message = snapshot.operationMessage {
                HStack(spacing: 7) {
                    Image(systemName: "hourglass")
                        .foregroundStyle(.orange)
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if let error = snapshot.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(1)
            } else {
                UsageRows(usage: snapshot.codex)
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                primaryAction
                Button(intent: RelayControlIntent(action: .rebuildRestart)) {
                    Label("Rebuild & restart", systemImage: "hammer.fill")
                }
                .disabled(snapshot.relayState.isBusy || snapshot.relayState == .unmanaged)
                Spacer(minLength: 0)
                Button(intent: RelayControlIntent(action: .refresh)) {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh Relay and Codex status")
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.bordered)
        }
        .padding(14)
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [Color.blue.opacity(0.12), Color.purple.opacity(0.06)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    @ViewBuilder
    private var primaryAction: some View {
        if snapshot.relayState == .stopped || snapshot.relayState == .buildFailed {
            Button(intent: RelayControlIntent(action: .start)) {
                Label("Start", systemImage: "play.fill")
            }
            .disabled(snapshot.relayState.isBusy || !snapshot.buildAvailable)
        } else {
            Button(intent: RelayControlIntent(action: .stop)) {
                Label("Stop", systemImage: "stop.fill")
            }
            .disabled(snapshot.relayState.isBusy || snapshot.relayState == .unmanaged)
        }
    }

    private var statusColor: Color {
        switch snapshot.relayState {
        case .running: .green
        case .starting, .stopping, .rebuilding, .restarting: .orange
        case .degraded, .buildFailed, .unmanaged: .red
        case .stopped: .secondary
        }
    }
}

private struct ServiceDot: View {
    let title: String
    let online: Bool

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(online ? .green : .secondary.opacity(0.55))
                .frame(width: 6, height: 6)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

struct UsageBar: View {
    let usedPercent: Int

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.secondary.opacity(0.18))
                Capsule()
                    .fill(usedPercent >= 90 ? Color.red : Color.blue)
                    .frame(width: geometry.size.width * Double(min(100, max(0, usedPercent))) / 100)
            }
        }
        .frame(height: 5)
        .accessibilityLabel("Usage")
        .accessibilityValue("\(usedPercent) percent")
    }
}

private struct UsageRows: View {
    let usage: CodexUsageSnapshot

    var body: some View {
        if usage.windows.isEmpty {
            Text(usage.error ?? "Codex did not report a usage window")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            VStack(spacing: 5) {
                ForEach(usage.windows.prefix(2)) { window in
                    HStack(spacing: 8) {
                        Text("Codex \(window.label)")
                            .font(.caption)
                            .frame(width: 88, alignment: .leading)
                            .lineLimit(1)
                        UsageBar(usedPercent: window.usedPercent)
                        Text("\(window.usedPercent)%")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .frame(width: 34, alignment: .trailing)
                        if let resetsAt = window.resetsAt {
                            Text(resetsAt, style: .relative)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 55, alignment: .trailing)
                        }
                    }
                }
            }
        }
    }
}
