import Domain
import Foundation
import Testing

@testable import Grading

/// Plays back a fixed list of network outcomes and remembers the requests it was given.
actor ScriptedHTTPClient: HTTPClient {
    enum Step {
        case reply(status: Int, body: Data)
        case fail(URLError.Code)
    }

    private var steps: [Step]
    private(set) var requests: [URLRequest] = []

    init(_ steps: [Step]) {
        self.steps = steps
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        guard !steps.isEmpty else { throw URLError(.cannotConnectToHost) }
        switch steps.removeFirst() {
        case .fail(let code):
            throw URLError(code)
        case .reply(let status, let body):
            let url = request.url ?? URL(fileURLWithPath: "/")
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
            return (body, response ?? HTTPURLResponse())
        }
    }
}

/// An API key held in memory.
final class InMemoryKeyStore: APIKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var key: String?

    init(key: String? = "test-key") {
        self.key = key
    }

    func load() throws -> String? { lock.withLock { key } }
    func save(_ key: String) throws { lock.withLock { self.key = key } }
    func delete() throws { lock.withLock { key = nil } }
}

/// A JSON object from `data`; fails the test if it is missing or not an object.
func jsonObject(_ data: Data?) throws -> [String: Any] {
    let data = try #require(data)
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

enum Fixtures {
    static let gradeJSON = """
        {"score": 0.8, "feedback": "Good, but mention the inverse.", \
        "matched_points": ["closure", "identity"], "missing_points": ["inverses"]}
        """

    /// A successful Messages API reply whose text is `text`.
    static func reply(
        _ text: String = gradeJSON, inputTokens: Int = 1000, outputTokens: Int = 200, stopReason: String = "end_turn"
    ) -> ScriptedHTTPClient.Step {
        let body: [String: Any] = [
            "content": [["type": "text", "text": text]],
            "usage": ["input_tokens": inputTokens, "output_tokens": outputTokens],
            "stop_reason": stopReason,
        ]
        return .reply(status: 200, body: (try? JSONSerialization.data(withJSONObject: body)) ?? Data())
    }

    static func status(_ code: Int) -> ScriptedHTTPClient.Step {
        .reply(status: code, body: Data("{\"type\":\"error\"}".utf8))
    }

    static func request(answer: String = "A group is a set with an operation.") -> GradingRequest {
        GradingRequest(
            prompt: "Define a group.", referenceAnswer: "A set with an associative operation, identity and inverses.",
            gradingNotes: "Must mention inverses.", learningOutcomes: ["Define a group"], answer: answer)
    }

    /// Settings stored in a throwaway defaults domain.
    static func settings() -> GradingSettings {
        let name = "cards-grading-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defaults.removePersistentDomain(forName: name)
        return GradingSettings(defaults: defaults)
    }
}
