import Foundation

protocol CodexUsageFetching: Sendable {
    func fetch(repositoryPath: String) async -> CodexUsageSnapshot
}

actor CodexUsageService: CodexUsageFetching {
    func fetch(repositoryPath: String) async -> CodexUsageSnapshot {
        do {
            let command = try Self.resolveCommand(repositoryPath: repositoryPath)
            return try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    do {
                        continuation.resume(returning: try Self.fetchSynchronously(command: command))
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        } catch {
            return CodexUsageSnapshot(
                planType: nil,
                windows: [],
                fetchedAt: .now,
                error: error.localizedDescription
            )
        }
    }

    nonisolated static func resolveCommand(
        repositoryPath: String,
        environment: [String: String] = CompanionEnvironment.processEnvironment()
    ) throws -> URL {
        let environmentURL = URL(fileURLWithPath: repositoryPath).appending(path: ".env")
        let configured = (try? String(contentsOf: environmentURL, encoding: .utf8))
            .flatMap { environmentValue(named: "RELAY_CODEX_COMMAND", contents: $0) }
            ?? "codex"
        let expanded = NSString(string: configured).expandingTildeInPath
        if expanded.contains("/") {
            guard FileManager.default.isExecutableFile(atPath: expanded) else {
                throw CodexUsageError.commandNotFound(configured)
            }
            return URL(fileURLWithPath: expanded)
        }
        for directory in environment["PATH", default: ""].split(separator: ":") {
            let candidate = URL(fileURLWithPath: String(directory)).appending(path: expanded)
            if FileManager.default.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        throw CodexUsageError.commandNotFound(configured)
    }

    nonisolated static func environmentValue(named name: String, contents: String) -> String? {
        for rawLine in contents.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            let withoutExport = line.hasPrefix("export ") ? String(line.dropFirst(7)) : line
            guard let separator = withoutExport.firstIndex(of: "=") else { continue }
            let key = withoutExport[..<separator].trimmingCharacters(in: .whitespaces)
            guard key == name else { continue }
            var value = withoutExport[withoutExport.index(after: separator)...]
                .trimmingCharacters(in: .whitespaces)
            if value.count >= 2,
               (value.first == "\"" && value.last == "\"" || value.first == "'" && value.last == "'") {
                value.removeFirst()
                value.removeLast()
            }
            return value
        }
        return nil
    }

    private nonisolated static func fetchSynchronously(command: URL) throws -> CodexUsageSnapshot {
        let process = Process()
        let input = Pipe()
        let output = Pipe()
        let collector = JSONLineCollector(responseID: 2)
        output.fileHandleForReading.readabilityHandler = { handle in
            collector.consume(handle.availableData)
        }
        defer { output.fileHandleForReading.readabilityHandler = nil }

        process.executableURL = command
        process.arguments = ["app-server", "--stdio"]
        process.environment = CompanionEnvironment.processEnvironment()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw CodexUsageError.launchFailed(error.localizedDescription)
        }

        let messages: [[String: Any]] = [
            [
                "id": 1,
                "method": "initialize",
                "params": [
                    "clientInfo": [
                        "name": "relay-companion",
                        "title": "Relay Companion",
                        "version": "1.0",
                    ],
                    "capabilities": [
                        "experimentalApi": true,
                        "requestAttestation": false,
                    ],
                ],
            ],
            ["method": "initialized"],
            ["id": 2, "method": "account/rateLimits/read", "params": NSNull()],
        ]
        let payload = try messages
            .map { try JSONSerialization.data(withJSONObject: $0) }
            .reduce(into: Data()) { result, message in
                result.append(message)
                result.append(0x0A)
            }
        try input.fileHandleForWriting.write(contentsOf: payload)

        let response = collector.wait(timeout: 15)
        try? input.fileHandleForWriting.close()
        if process.isRunning {
            process.terminate()
            process.waitUntilExit()
        }
        guard let response else { throw CodexUsageError.timedOut }

        let decoded = try JSONDecoder().decode(RateLimitResponse.self, from: response)
        if let message = decoded.error?.message {
            throw CodexUsageError.server(message)
        }
        guard let result = decoded.result else {
            throw CodexUsageError.invalidResponse
        }
        let rateLimits = result.rateLimitsByLimitId?["codex"] ?? result.rateLimits
        let windows = [
            rateLimits.primary.map { usageWindow(id: "primary", window: $0) },
            rateLimits.secondary.map { usageWindow(id: "secondary", window: $0) },
        ].compactMap { $0 }
        return CodexUsageSnapshot(
            planType: rateLimits.planType,
            windows: windows,
            fetchedAt: .now,
            error: nil
        )
    }

    private nonisolated static func usageWindow(id: String, window: RateLimitWindow) -> CodexUsageWindow {
        CodexUsageWindow(
            id: id,
            label: windowLabel(minutes: window.windowDurationMins, fallback: id.capitalized),
            usedPercent: min(100, max(0, window.usedPercent)),
            windowDurationMinutes: window.windowDurationMins,
            resetsAt: window.resetsAt.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        )
    }

    nonisolated static func windowLabel(minutes: Int?, fallback: String) -> String {
        guard let minutes else { return fallback }
        switch minutes {
        case 300: return "5-hour"
        case 10_080: return "Weekly"
        default:
            if minutes.isMultiple(of: 1_440) { return "\(minutes / 1_440)-day" }
            if minutes.isMultiple(of: 60) { return "\(minutes / 60)-hour" }
            return "\(minutes)-minute"
        }
    }
}

private final class JSONLineCollector: @unchecked Sendable {
    private let responseID: Int
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private var buffer = Data()
    private var response: Data?

    init(responseID: Int) {
        self.responseID = responseID
    }

    func consume(_ data: Data) {
        guard !data.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[..<newline]
            buffer.removeSubrange(...newline)
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  object["id"] as? Int == responseID
            else { continue }
            response = Data(line)
            semaphore.signal()
            return
        }
    }

    func wait(timeout: TimeInterval) -> Data? {
        guard semaphore.wait(timeout: .now() + timeout) == .success else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return response
    }
}

private struct RateLimitResponse: Decodable {
    let result: Result?
    let error: RPCError?

    struct Result: Decodable {
        let rateLimits: RateLimitSnapshot
        let rateLimitsByLimitId: [String: RateLimitSnapshot]?
    }

    struct RPCError: Decodable { let message: String }
}

private struct RateLimitSnapshot: Decodable {
    let primary: RateLimitWindow?
    let secondary: RateLimitWindow?
    let planType: String?
}

private struct RateLimitWindow: Decodable {
    let usedPercent: Int
    let windowDurationMins: Int?
    let resetsAt: Int64?
}

private enum CodexUsageError: LocalizedError {
    case commandNotFound(String)
    case launchFailed(String)
    case timedOut
    case invalidResponse
    case server(String)

    var errorDescription: String? {
        switch self {
        case let .commandNotFound(command): "Codex command is not executable: \(command)"
        case let .launchFailed(message): "Unable to launch Codex: \(message)"
        case .timedOut: "Codex usage request timed out."
        case .invalidResponse: "Codex returned an invalid usage response."
        case let .server(message): message
        }
    }
}
