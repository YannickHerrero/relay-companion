import Foundation

enum RelayRuntimeState: String, Codable, Sendable {
    case stopped
    case starting
    case running
    case stopping
    case rebuilding
    case restarting
    case buildFailed
    case degraded
    case unmanaged

    var title: String {
        switch self {
        case .stopped: "Stopped"
        case .starting: "Starting"
        case .running: "Running"
        case .stopping: "Stopping"
        case .rebuilding: "Rebuilding"
        case .restarting: "Restarting"
        case .buildFailed: "Build failed"
        case .degraded: "Degraded"
        case .unmanaged: "Running outside Companion"
        }
    }

    var isBusy: Bool {
        switch self {
        case .starting, .stopping, .rebuilding, .restarting: true
        default: false
        }
    }
}

enum ServeState: String, Codable, Sendable {
    case active
    case inactive
    case conflict
    case unavailable
}

struct CodexUsageWindow: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let label: String
    let usedPercent: Int
    let windowDurationMinutes: Int?
    let resetsAt: Date?
}

struct CodexUsageSnapshot: Codable, Equatable, Sendable {
    let planType: String?
    let windows: [CodexUsageWindow]
    let fetchedAt: Date
    let error: String?

    static let unavailable = CodexUsageSnapshot(
        planType: nil,
        windows: [],
        fetchedAt: .distantPast,
        error: "Usage unavailable"
    )
}

struct CompanionSnapshot: Codable, Equatable, Sendable {
    let relayState: RelayRuntimeState
    let updatedAt: Date
    let buildAvailable: Bool
    let serviceLoaded: Bool
    let webOnline: Bool
    let workerOnline: Bool
    let serveState: ServeState
    let codexAuthenticated: Bool?
    let operationMessage: String?
    let error: String?
    let codex: CodexUsageSnapshot

    static let unavailable = CompanionSnapshot(
        relayState: .stopped,
        updatedAt: .distantPast,
        buildAvailable: false,
        serviceLoaded: false,
        webOnline: false,
        workerOnline: false,
        serveState: .unavailable,
        codexAuthenticated: nil,
        operationMessage: "Relay Companion is offline",
        error: nil,
        codex: .unavailable
    )

    static let previewRunning = CompanionSnapshot(
        relayState: .running,
        updatedAt: .now,
        buildAvailable: true,
        serviceLoaded: true,
        webOnline: true,
        workerOnline: true,
        serveState: .active,
        codexAuthenticated: true,
        operationMessage: nil,
        error: nil,
        codex: CodexUsageSnapshot(
            planType: "plus",
            windows: [
                CodexUsageWindow(
                    id: "primary",
                    label: "Weekly",
                    usedPercent: 26,
                    windowDurationMinutes: 10_080,
                    resetsAt: .now.addingTimeInterval(6 * 86_400 + 14 * 3_600)
                )
            ],
            fetchedAt: .now,
            error: nil
        )
    )
}
