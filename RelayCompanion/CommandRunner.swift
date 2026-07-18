import Foundation

struct CommandResult: Sendable {
    let output: String
    let exitCode: Int32
}

enum CommandRunnerError: LocalizedError {
    case launchFailed(String)
    case timedOut
    case failed(exitCode: Int32, output: String)

    var errorDescription: String? {
        switch self {
        case let .launchFailed(message): message
        case .timedOut: "The command timed out."
        case let .failed(exitCode, output):
            output.isEmpty ? "Command failed with exit code \(exitCode)." : output
        }
    }
}

protocol CommandExecuting: Sendable {
    func run(
        executable: URL,
        arguments: [String],
        environment: [String: String],
        timeout: TimeInterval,
        logURL: URL
    ) async throws -> CommandResult
}

actor CommandRunner: CommandExecuting {
    func run(
        executable: URL,
        arguments: [String],
        environment: [String: String],
        timeout: TimeInterval,
        logURL: URL
    ) async throws -> CommandResult {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    continuation.resume(
                        returning: try Self.runSynchronously(
                            executable: executable,
                            arguments: arguments,
                            environment: environment,
                            timeout: timeout,
                            logURL: logURL
                        )
                    )
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private nonisolated static func runSynchronously(
        executable: URL,
        arguments: [String],
        environment: [String: String],
        timeout: TimeInterval,
        logURL: URL
    ) throws -> CommandResult {
        let fileManager = FileManager.default
        try fileManager.createDirectory(
            at: logURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if !fileManager.fileExists(atPath: logURL.path) {
            fileManager.createFile(atPath: logURL.path, contents: nil)
        }
        let outputHandle = try FileHandle(forWritingTo: logURL)
        defer { try? outputHandle.close() }
        try outputHandle.truncate(atOffset: 0)

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardOutput = outputHandle
        process.standardError = outputHandle

        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do {
            try process.run()
        } catch {
            throw CommandRunnerError.launchFailed(error.localizedDescription)
        }

        if finished.wait(timeout: .now() + timeout) == .timedOut {
            process.terminate()
            _ = finished.wait(timeout: .now() + 5)
            throw CommandRunnerError.timedOut
        }
        try outputHandle.synchronize()
        let data = (try? Data(contentsOf: logURL)) ?? Data()
        let output = String(decoding: data, as: UTF8.self)
        let result = CommandResult(output: output, exitCode: process.terminationStatus)
        if result.exitCode != 0 {
            throw CommandRunnerError.failed(
                exitCode: result.exitCode,
                output: String(output.suffix(4_000)).trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        return result
    }
}

enum CompanionEnvironment {
    static func processEnvironment(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let additions = [
            homeDirectory.appending(path: ".local/share/mise/shims").path,
            homeDirectory.appending(path: ".local/bin").path,
            "/opt/homebrew/bin",
            "/opt/homebrew/sbin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
            "/usr/sbin",
            "/sbin",
        ]
        let existing = environment["PATH", default: ""].split(separator: ":").map(String.init)
        environment["PATH"] = Array(NSOrderedSet(array: additions + existing))
            .compactMap { $0 as? String }
            .joined(separator: ":")
        return environment
    }
}
