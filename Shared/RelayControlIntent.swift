import AppIntents
import Foundation

enum RelayControlAction: String, AppEnum, Codable, Sendable {
    case start
    case stop
    case rebuildRestart
    case refresh

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Relay action")
    static let caseDisplayRepresentations: [RelayControlAction: DisplayRepresentation] = [
        .start: "Start",
        .stop: "Stop",
        .rebuildRestart: "Rebuild & restart",
        .refresh: "Refresh",
    ]

    var pathComponent: String {
        switch self {
        case .start: "start"
        case .stop: "stop"
        case .rebuildRestart: "rebuild-restart"
        case .refresh: "refresh"
        }
    }
}

struct RelayControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Control Relay"
    static let description = IntentDescription("Start, stop, rebuild, or refresh Relay.")
    static let openAppWhenRun = true

    @Parameter(title: "Action")
    var action: RelayControlAction

    init() {
        action = .refresh
    }

    init(action: RelayControlAction) {
        self.action = action
    }

    func perform() async throws -> some IntentResult {
        try await LocalActionClient.send(action)
        return .result()
    }
}
