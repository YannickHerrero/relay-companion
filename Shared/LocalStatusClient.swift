import Foundation

enum CompanionEndpoint {
    static let port = 43_128
    static let statusURL = URL(string: "http://127.0.0.1:\(port)/v1/status")!

    static func actionURL(_ action: RelayControlAction) -> URL {
        URL(string: "http://127.0.0.1:\(port)/v1/actions/\(action.pathComponent)")!
    }
}

enum LocalStatusClient {
    static func fetch(session: URLSession = .shared) async -> CompanionSnapshot {
        do {
            var request = URLRequest(url: CompanionEndpoint.statusURL)
            request.timeoutInterval = 2
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                return .unavailable
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(CompanionSnapshot.self, from: data)
        } catch {
            return .unavailable
        }
    }
}

enum LocalActionClient {
    static func send(_ action: RelayControlAction, session: URLSession = .shared) async throws {
        var request = URLRequest(url: CompanionEndpoint.actionURL(action))
        request.httpMethod = "POST"
        request.timeoutInterval = 1
        request.setValue("1", forHTTPHeaderField: "X-Relay-Companion-Intent")

        for attempt in 0..<10 {
            if let (_, response) = try? await session.data(for: request),
               let httpResponse = response as? HTTPURLResponse,
               (200..<300).contains(httpResponse.statusCode) {
                return
            }
            if attempt < 9 {
                try await Task.sleep(for: .milliseconds(200))
            }
        }
        throw LocalControlError.companionUnavailable
    }
}

enum LocalControlError: LocalizedError {
    case companionUnavailable

    var errorDescription: String? {
        "Relay Companion did not respond. Open the app and try again."
    }
}
