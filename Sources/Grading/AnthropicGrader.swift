public import Domain
import Foundation

/// Grades written answers with the Anthropic Messages API, using the model and spend limit in `GradingSettings`.
public struct AnthropicGrader: AnswerGrader {
    private let client: AnthropicClient

    /// `retryDelays` is how long to wait before each retry of a request that failed for a temporary reason.
    public init(
        keys: any APIKeyStore, settings: GradingSettings, http: any HTTPClient = URLSessionHTTPClient(),
        clock: any AppClock = SystemClock(), retryDelays: [Duration] = [.seconds(1), .seconds(3)]
    ) {
        client = AnthropicClient(keys: keys, settings: settings, http: http, clock: clock, retryDelays: retryDelays)
    }

    public func grade(_ request: GradingRequest) async throws -> Grade {
        let reply = try await client.complete(
            system: GradingPrompt.system, user: try GradingPrompt.userMessage(for: request),
            schema: GradingPrompt.replySchema)
        let fields = try client.fields(GradeFields.self, in: reply)
        // The schema cannot limit the score to 0...1, so it is checked here.
        guard (0...1).contains(fields.score) else { throw AppError.grading(.unusableResponse) }
        return Grade(
            score: fields.score, feedback: fields.feedback.trimmed, matchedPoints: fields.matchedPoints,
            missingPoints: fields.missingPoints, model: reply.model.rawValue, promptVersion: GradingPrompt.version)
    }

    public func verifyKey(_ key: String) async throws {
        try await client.verifyKey(key)
    }
}

/// The grade the model writes as its reply text.
private struct GradeFields: Decodable {
    let score: Double
    let feedback: String
    let matchedPoints: [String]
    let missingPoints: [String]
}
