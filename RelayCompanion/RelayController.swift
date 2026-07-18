import Foundation
import WidgetKit

@MainActor
final class RelayController: ObservableObject {
    @Published private(set) var snapshot = CompanionSnapshot.unavailable
    @Published private(set) var repositoryPath: String

    private let commandRunner: any CommandExecuting
    private let codexUsageService: any CodexUsageFetching
    private var server: LocalControlServer?
    private var refreshTask: Task<Void, Never>?
    private var started = false
    private var operationInProgress = false

    init(
        commandRunner: any CommandExecuting = CommandRunner(),
        codexUsageService: any CodexUsageFetching = CodexUsageService(),
        repositoryPath: String? = nil
    ) {
        self.commandRunner = commandRunner
        self.codexUsageService = codexUsageService
        self.repositoryPath = repositoryPath
            ?? UserDefaults.standard.string(forKey: "relayRepositoryPath")
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "dev/relay").path
    }

    func start() {
        guard !started else { return }
        started = true
        let server = LocalControlServer(
            snapshotProvider: { [weak self] in self?.snapshot ?? .unavailable },
            actionHandler: { [weak self] action in self?.perform(action) ?? false }
        )
        do {
            try server.start()
            self.server = server
        } catch {
            snapshot = snapshot.with(error: "Local widget service failed: \(error.localizedDescription)")
        }
        Task { await refresh() }
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard let self, !self.operationInProgress else { continue }
                await self.refresh()
            }
        }
    }

    func setRepositoryPath(_ path: String) {
        let expanded = NSString(string: path).expandingTildeInPath
        repositoryPath = URL(fileURLWithPath: expanded).standardizedFileURL.path
        UserDefaults.standard.set(repositoryPath, forKey: "relayRepositoryPath")
        Task { await refresh() }
    }

    @discardableResult
    func perform(_ action: RelayControlAction) -> Bool {
        guard !operationInProgress else { return false }
        if snapshot.relayState == .unmanaged, action != .refresh {
            snapshot = snapshot.with(error: "Relay is running outside Companion; stop that process manually first.")
            reloadWidget()
            return false
        }
        if action == .refresh {
            Task { await refresh(forceCodex: true) }
            return true
        }

        operationInProgress = true
        snapshot = snapshot.with(
            state: action.pendingState,
            operationMessage: action.pendingMessage,
            error: nil
        )
        reloadWidget()
        Task { [weak self] in
            guard let self else { return }
            do {
                _ = try await self.runMakeTarget(action.makeTarget, timeout: action.timeout)
                self.operationInProgress = false
                await self.refresh()
            } catch {
                self.operationInProgress = false
                await self.refresh()
                let state: RelayRuntimeState = action == .rebuildRestart ? .buildFailed : self.snapshot.relayState
                self.snapshot = self.snapshot.with(
                    state: state,
                    operationMessage: nil,
                    error: error.localizedDescription
                )
                self.reloadWidget()
            }
        }
        return true
    }

    func refresh(forceCodex: Bool = false) async {
        guard !operationInProgress else { return }
        do {
            let result = try await runMakeTarget("status-json", timeout: 30)
            guard !operationInProgress else { return }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let status = try decoder.decode(RelayStatusResponse.self, from: Data(result.output.utf8))
            snapshot = status.snapshot(preserving: snapshot.codex)

            let usageIsStale = Date.now.timeIntervalSince(snapshot.codex.fetchedAt) >= 300
            if forceCodex || usageIsStale {
                let usage = await codexUsageService.fetch(repositoryPath: repositoryPath)
                guard !operationInProgress else { return }
                snapshot = snapshot.with(codex: usage)
            }
        } catch {
            guard !operationInProgress else { return }
            snapshot = snapshot.with(
                operationMessage: nil,
                error: "Unable to read Relay status: \(error.localizedDescription)"
            )
        }
        reloadWidget()
    }

    private func runMakeTarget(_ target: String, timeout: TimeInterval) async throws -> CommandResult {
        let repositoryURL = URL(fileURLWithPath: repositoryPath, isDirectory: true)
        guard FileManager.default.fileExists(atPath: repositoryURL.appending(path: "Makefile").path),
              FileManager.default.fileExists(atPath: repositoryURL.appending(path: "scripts/relay-control.sh").path)
        else {
            throw RelayControllerError.invalidRepository(repositoryPath)
        }
        let logURL = FileManager.default.homeDirectoryForCurrentUser
            .appending(path: ".relay/logs/companion-last-command.log")
        return try await commandRunner.run(
            executable: URL(fileURLWithPath: "/usr/bin/make"),
            arguments: ["-C", repositoryPath, target],
            environment: CompanionEnvironment.processEnvironment(),
            timeout: timeout,
            logURL: logURL
        )
    }

    private func reloadWidget() {
        WidgetCenter.shared.reloadTimelines(ofKind: "RelayControlWidget")
    }
}

private enum RelayControllerError: LocalizedError {
    case invalidRepository(String)

    var errorDescription: String? {
        switch self {
        case let .invalidRepository(path): "Relay repository is not valid: \(path)"
        }
    }
}

struct RelayStatusResponse: Decodable {
    let state: String
    let updatedAt: Date
    let buildAvailable: Bool
    let service: Service
    let web: Web
    let worker: Worker
    let tailscale: Tailscale

    struct Service: Decodable { let loaded: Bool }
    struct Web: Decodable { let reachable: Bool }
    struct Worker: Decodable {
        let online: Bool
        let agentReady: Bool?
    }
    struct Tailscale: Decodable { let state: String }

    func snapshot(preserving codex: CodexUsageSnapshot) -> CompanionSnapshot {
        CompanionSnapshot(
            relayState: RelayRuntimeState(rawValue: state) ?? .degraded,
            updatedAt: updatedAt,
            buildAvailable: buildAvailable,
            serviceLoaded: service.loaded,
            webOnline: web.reachable,
            workerOnline: worker.online,
            serveState: ServeState(rawValue: tailscale.state) ?? .unavailable,
            codexAuthenticated: worker.agentReady,
            operationMessage: nil,
            error: nil,
            codex: codex
        )
    }
}

private extension RelayControlAction {
    var makeTarget: String {
        switch self {
        case .start: "start"
        case .stop: "stop"
        case .rebuildRestart: "rebuild-restart"
        case .refresh: "status-json"
        }
    }

    var pendingState: RelayRuntimeState {
        switch self {
        case .start: .starting
        case .stop: .stopping
        case .rebuildRestart: .rebuilding
        case .refresh: .stopped
        }
    }

    var pendingMessage: String {
        switch self {
        case .start: "Starting Relay…"
        case .stop: "Stopping Relay…"
        case .rebuildRestart: "Rebuilding Relay…"
        case .refresh: "Refreshing…"
        }
    }

    var timeout: TimeInterval {
        self == .rebuildRestart ? 1_800 : 90
    }
}

private extension CompanionSnapshot {
    func with(
        state: RelayRuntimeState? = nil,
        operationMessage: String? = nil,
        error: String? = nil,
        codex: CodexUsageSnapshot? = nil
    ) -> CompanionSnapshot {
        CompanionSnapshot(
            relayState: state ?? relayState,
            updatedAt: .now,
            buildAvailable: buildAvailable,
            serviceLoaded: serviceLoaded,
            webOnline: webOnline,
            workerOnline: workerOnline,
            serveState: serveState,
            codexAuthenticated: codexAuthenticated ?? codex.map { $0.error == nil },
            operationMessage: operationMessage,
            error: error,
            codex: codex ?? self.codex
        )
    }
}
