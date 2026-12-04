public import Domain
import Foundation

/// Checks decks against a revision guide with the Anthropic Messages API, using the model chosen for making cards and
/// the monthly spend limit in `GradingSettings`.
public struct AnthropicCurriculumChecker: CurriculumChecker {
    /// Room for a long guide's topics, with room to think. Streamed, so it cannot time out.
    private static let maxReplyTokens = 32_000
    /// About how many output tokens a check's reply takes, for the estimate: a summary and some tens of topics.
    private static let expectedReplyTokens = 6_000

    private let client: AnthropicClient
    private let settings: GradingSettings

    /// `retryDelays` is how long to wait before each retry of a request that failed for a temporary reason.
    public init(
        keys: any APIKeyStore, settings: GradingSettings, http: any HTTPClient = URLSessionHTTPClient(),
        clock: any AppClock = SystemClock(), retryDelays: [Duration] = [.seconds(1), .seconds(3)]
    ) {
        self.settings = settings
        client = AnthropicClient(keys: keys, settings: settings, http: http, clock: clock, retryDelays: retryDelays)
    }

    public func estimate(_ request: CurriculumCheckRequest) async throws -> GenerationEstimate {
        let messageRequest = try self.messageRequest(for: request)
        let inputTokens = try await client.countInputTokens(messageRequest)
        return GenerationEstimate(
            inputTokens: inputTokens, outputTokens: Self.expectedReplyTokens,
            cost: messageRequest.model.cost(inputTokens: inputTokens, outputTokens: Self.expectedReplyTokens))
    }

    public func check(_ request: CurriculumCheckRequest) async throws -> CurriculumReply {
        let reply = try await client.complete(try messageRequest(for: request))
        let fields = try client.fields(Reply.self, in: reply)
        return CurriculumReply(
            summary: fields.summary.trimmed,
            topics: fields.topics.compactMap { topic in
                guard let coverage = CurriculumCoverage(rawValue: topic.coverage), !topic.title.isBlank else {
                    return nil
                }
                return CurriculumReply.Topic(
                    title: topic.title.trimmed, section: topic.section.trimmedOrNil, coverage: coverage,
                    cardNumbers: topic.cardNumbers, note: topic.note.trimmed)
            })
    }

    private func messageRequest(for request: CurriculumCheckRequest) throws -> AnthropicClient.Request {
        AnthropicClient.Request(
            system: CurriculumPrompt.system, content: try CurriculumPrompt.content(for: request),
            schema: CurriculumPrompt.replySchema, model: settings.generationModel, maxTokens: Self.maxReplyTokens,
            isStreamed: true)
    }
}

/// The reply the model writes.
private struct Reply: Decodable {
    struct Topic: Decodable {
        let title: String
        let section: String
        let coverage: String
        let cardNumbers: [Int]
        let note: String
    }

    let summary: String
    let topics: [Topic]
}
