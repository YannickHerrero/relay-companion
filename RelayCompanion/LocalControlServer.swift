import Foundation
@preconcurrency import Network

final class LocalControlServer: @unchecked Sendable {
    typealias SnapshotProvider = @MainActor @Sendable () -> CompanionSnapshot
    typealias ActionHandler = @MainActor @Sendable (RelayControlAction) -> Bool

    private let snapshotProvider: SnapshotProvider
    private let actionHandler: ActionHandler
    private let queue = DispatchQueue(label: "com.yannickherrero.relaycompanion.local-server")
    private var listener: NWListener?

    init(snapshotProvider: @escaping SnapshotProvider, actionHandler: @escaping ActionHandler) {
        self.snapshotProvider = snapshotProvider
        self.actionHandler = actionHandler
    }

    func start() throws {
        guard listener == nil else { return }
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(
            host: .ipv4(IPv4Address("127.0.0.1")!),
            port: NWEndpoint.Port(rawValue: UInt16(CompanionEndpoint.port))!
        )
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            self?.receiveRequest(on: connection)
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func receiveRequest(on connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            guard let self, let data, let request = HTTPRequest(data: data) else {
                Self.respond(on: connection, status: 400, body: Data())
                return
            }
            Task { @MainActor in
                let response = self.response(for: request)
                Self.respond(on: connection, status: response.status, body: response.body)
            }
        }
    }

    @MainActor
    private func response(for request: HTTPRequest) -> (status: Int, body: Data) {
        if request.method == "GET", request.path == "/v1/status" {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            return (200, (try? encoder.encode(snapshotProvider())) ?? Data())
        }
        if request.method == "POST",
           request.headers["origin"] == nil,
           request.headers["x-relay-companion-intent"] == "1",
           let action = RelayControlAction(pathComponent: request.path.replacingOccurrences(of: "/v1/actions/", with: "")),
           request.path.hasPrefix("/v1/actions/") {
            return actionHandler(action) ? (202, Data()) : (409, Data())
        }
        return (404, Data())
    }

    private static func respond(on connection: NWConnection, status: Int, body: Data) {
        let reason = switch status {
        case 200: "OK"
        case 202: "Accepted"
        case 400: "Bad Request"
        case 409: "Conflict"
        default: "Not Found"
        }
        let headers = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var response = Data(headers.utf8)
        response.append(body)
        connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
    }
}

private struct HTTPRequest {
    let method: String
    let path: String
    let headers: [String: String]

    init?(data: Data) {
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        let lines = text.components(separatedBy: "\r\n")
        let requestLine = lines.first?.split(separator: " ") ?? []
        guard requestLine.count >= 2 else { return nil }
        method = String(requestLine[0])
        path = String(requestLine[1])
        var parsedHeaders: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let separator = line.firstIndex(of: ":") else { continue }
            parsedHeaders[String(line[..<separator]).lowercased()] = String(line[line.index(after: separator)...])
                .trimmingCharacters(in: .whitespaces)
        }
        headers = parsedHeaders
    }
}

private extension RelayControlAction {
    init?(pathComponent: String) {
        switch pathComponent {
        case "start": self = .start
        case "stop": self = .stop
        case "rebuild-restart": self = .rebuildRestart
        case "refresh": self = .refresh
        default: return nil
        }
    }
}
