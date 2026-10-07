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

    /// Streamed replies are scripted the same way, with the event stream as the body.
    func stream(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try await send(request)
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

/// The text of the user's message in a request body: its one text block.
func messageText(_ body: [String: Any]) throws -> String {
    let message = try #require((body["messages"] as? [[String: Any]])?.first)
    let blocks = try #require(message["content"] as? [[String: Any]])
    return try #require(blocks.first { $0["type"] as? String == "text" }?["text"] as? String)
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

    /// A successful streamed Messages API reply whose text is `text`, sent in two pieces as the API streams it.
    static func streamedReply(
        _ text: String, inputTokens: Int = 50_000, outputTokens: Int = 3_000, stopReason: String = "end_turn"
    ) -> ScriptedHTTPClient.Step {
        let half = text.index(text.startIndex, offsetBy: text.count / 2)
        let events: [[String: Any]] = [
            ["type": "message_start", "message": ["usage": ["input_tokens": inputTokens, "output_tokens": 1]]],
            ["type": "content_block_start", "index": 0, "content_block": ["type": "text", "text": ""]],
            [
                "type": "content_block_delta", "index": 0,
                "delta": ["type": "text_delta", "text": String(text[..<half])],
            ],
            ["type": "ping"],
            [
                "type": "content_block_delta", "index": 0,
                "delta": ["type": "text_delta", "text": String(text[half...])],
            ],
            ["type": "content_block_stop", "index": 0],
            ["type": "message_delta", "delta": ["stop_reason": stopReason], "usage": ["output_tokens": outputTokens]],
            ["type": "message_stop"],
        ]
        let lines = events.flatMap { event -> [String] in
            let data = (try? JSONSerialization.data(withJSONObject: event)) ?? Data()
            return ["event: \(event["type"] ?? "")", "data: \(String(bytes: data, encoding: .utf8) ?? "")"]
        }
        return .reply(status: 200, body: Data(lines.joined(separator: "\n").utf8))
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
