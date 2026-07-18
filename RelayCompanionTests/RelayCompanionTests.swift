import AppKit
import Foundation
import SwiftUI
import Testing
@testable import Relay_Companion

struct RelayCompanionTests {
    @Test func snapshotRoundTripsThroughWidgetJSON() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let data = try encoder.encode(CompanionSnapshot.previewRunning)
        let decoded = try decoder.decode(CompanionSnapshot.self, from: data)

        #expect(decoded.relayState == CompanionSnapshot.previewRunning.relayState)
        #expect(decoded.codex.windows.first?.label == "Weekly")
        #expect(decoded.codex.windows.first?.usedPercent == 26)
        #expect(abs(decoded.updatedAt.timeIntervalSince(CompanionSnapshot.previewRunning.updatedAt)) < 1)
        #expect(abs(decoded.codex.fetchedAt.timeIntervalSince(CompanionSnapshot.previewRunning.codex.fetchedAt)) < 1)
        #expect(
            abs(
                decoded.codex.windows.first!.resetsAt!
                    .timeIntervalSince(CompanionSnapshot.previewRunning.codex.windows.first!.resetsAt!)
            ) < 1
        )
    }

    @Test func parsesCodexConfigurationAndWindowLabels() {
        let environment = """
        # Relay
        export RELAY_CODEX_COMMAND="/tmp/tools/codex"
        OTHER=value
        """

        #expect(
            CodexUsageService.environmentValue(named: "RELAY_CODEX_COMMAND", contents: environment)
                == "/tmp/tools/codex"
        )
        #expect(CodexUsageService.windowLabel(minutes: 300, fallback: "Primary") == "5-hour")
        #expect(CodexUsageService.windowLabel(minutes: 10_080, fallback: "Primary") == "Weekly")
        #expect(CodexUsageService.windowLabel(minutes: 1_440, fallback: "Primary") == "1-day")
        #expect(CodexUsageService.windowLabel(minutes: nil, fallback: "Primary") == "Primary")
    }

    @Test func commandRunnerCapturesOutputAndFailures() async throws {
        let runner = CommandRunner()
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let logURL = directory.appending(path: "command.log")
        defer { try? FileManager.default.removeItem(at: directory) }

        let result = try await runner.run(
            executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", "printf relay-ready"],
            environment: ProcessInfo.processInfo.environment,
            timeout: 5,
            logURL: logURL
        )
        #expect(result.output == "relay-ready")
        #expect(result.exitCode == 0)

        await #expect(throws: CommandRunnerError.self) {
            try await runner.run(
                executable: URL(fileURLWithPath: "/bin/sh"),
                arguments: ["-c", "printf expected-failure; exit 7"],
                environment: ProcessInfo.processInfo.environment,
                timeout: 5,
                logURL: logURL
            )
        }
    }

    @Test @MainActor func serializesLifecycleActions() async throws {
        let commandRunner = FakeCommandRunner(statusState: "running", actionDelay: .milliseconds(250))
        let controller = RelayController(
            commandRunner: commandRunner,
            codexUsageService: FakeCodexUsageService(),
            repositoryPath: relayRepositoryPath
        )

        #expect(controller.perform(.start))
        #expect(!controller.perform(.rebuildRestart))
        try await waitUntil { !controller.snapshot.relayState.isBusy }
        #expect(controller.snapshot.relayState == .running)
        #expect(await commandRunner.targets() == ["start", "status-json"])
    }

    @Test @MainActor func refusesDestructiveControlOfUnmanagedRelay() async throws {
        let commandRunner = FakeCommandRunner(statusState: "unmanaged")
        let controller = RelayController(
            commandRunner: commandRunner,
            codexUsageService: FakeCodexUsageService(),
            repositoryPath: relayRepositoryPath
        )

        await controller.refresh()
        #expect(controller.snapshot.relayState == .unmanaged)
        #expect(!controller.perform(.stop))
        #expect(controller.snapshot.error?.contains("outside Companion") == true)
    }

    @Test @MainActor func rendersWidgetStatesAndMenuBar() async throws {
        let outputDirectory = URL(fileURLWithPath: "/tmp/relay-companion-visuals", isDirectory: true)
        try? FileManager.default.removeItem(at: outputDirectory)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let states: [(String, CompanionSnapshot)] = [
            ("running", .previewRunning),
            ("stopped", snapshot(state: .stopped)),
            ("rebuilding", snapshot(state: .rebuilding, message: "Rebuilding Relay…")),
            ("error", snapshot(state: .buildFailed, error: "The last production build failed.")),
        ]
        for (name, snapshot) in states {
            try render(
                RelayWidgetView(snapshot: snapshot)
                    .frame(width: 360, height: 170)
                    .background(Color(nsColor: .windowBackgroundColor)),
                to: outputDirectory.appending(path: "widget-\(name)-light.png")
            )
            try render(
                RelayWidgetView(snapshot: snapshot)
                    .frame(width: 360, height: 170)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .environment(\.colorScheme, .dark),
                to: outputDirectory.appending(path: "widget-\(name)-dark.png")
            )
        }

        let controller = RelayController(
            commandRunner: FakeCommandRunner(statusState: "running"),
            codexUsageService: FakeCodexUsageService(),
            repositoryPath: relayRepositoryPath
        )
        await controller.refresh(forceCodex: true)
        try render(
            MenuBarView()
                .environmentObject(controller)
                .frame(width: 360)
                .background(Color(nsColor: .windowBackgroundColor)),
            to: outputDirectory.appending(path: "menu-bar-light.png")
        )

        #expect(FileManager.default.fileExists(atPath: outputDirectory.appending(path: "widget-running-light.png").path))
        #expect(FileManager.default.fileExists(atPath: outputDirectory.appending(path: "menu-bar-light.png").path))
    }

    private var relayRepositoryPath: String {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "dev/relay").path
    }

    @MainActor
    private func waitUntil(
        timeout: Duration = .seconds(3),
        condition: @escaping @MainActor () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition(), clock.now < deadline {
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(condition())
    }

    private func snapshot(
        state: RelayRuntimeState,
        message: String? = nil,
        error: String? = nil
    ) -> CompanionSnapshot {
        CompanionSnapshot(
            relayState: state,
            updatedAt: .now,
            buildAvailable: true,
            serviceLoaded: state != .stopped,
            webOnline: state == .running,
            workerOnline: state == .running,
            serveState: state == .running ? .active : .inactive,
            codexAuthenticated: true,
            operationMessage: message,
            error: error,
            codex: CompanionSnapshot.previewRunning.codex
        )
    }

    @MainActor
    private func render<V: View>(_ view: V, to url: URL) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let representation = image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)),
              let png = representation.representation(using: .png, properties: [:])
        else {
            throw VisualTestError.renderFailed
        }
        try png.write(to: url)
    }
}

private actor FakeCommandRunner: CommandExecuting {
    private let statusState: String
    private let actionDelay: Duration
    private var recordedTargets: [String] = []

    init(statusState: String, actionDelay: Duration = .zero) {
        self.statusState = statusState
        self.actionDelay = actionDelay
    }

    func run(
        executable: URL,
        arguments: [String],
        environment: [String: String],
        timeout: TimeInterval,
        logURL: URL
    ) async throws -> CommandResult {
        let target = arguments.last ?? ""
        recordedTargets.append(target)
        if target != "status-json" {
            try await Task.sleep(for: actionDelay)
            return CommandResult(output: "ok", exitCode: 0)
        }
        let active = statusState == "running"
        let reachable = active || statusState == "unmanaged"
        let json = """
        {"state":"\(statusState)","updatedAt":"2026-07-18T19:00:00Z","buildAvailable":true,"service":{"loaded":\(active)},"web":{"reachable":\(reachable)},"worker":{"online":\(active),"agentReady":true},"tailscale":{"state":"\(active ? "active" : "inactive")"}}
        """
        return CommandResult(output: json, exitCode: 0)
    }

    func targets() -> [String] {
        recordedTargets
    }
}

private struct FakeCodexUsageService: CodexUsageFetching {
    func fetch(repositoryPath: String) async -> CodexUsageSnapshot {
        CompanionSnapshot.previewRunning.codex
    }
}

private enum VisualTestError: Error {
    case renderFailed
}
