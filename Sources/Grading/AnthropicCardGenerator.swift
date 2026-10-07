public import Domain
import Foundation

/// Makes cards from pages of a document with the Anthropic Messages API, using the generation model and the monthly
/// spend limit in `GradingSettings`.
public struct AnthropicCardGenerator: CardGenerator {
    /// Room for a thorough set of cards from one chunk of pages, with room to think. Streamed, so it cannot time out.
    private static let maxReplyTokens = 32_000
    /// About how many output tokens one card takes, for the estimate.
    private static let tokensPerCard = 300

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

    public func estimate(_ request: GenerationRequest) async throws -> GenerationEstimate {
        let messageRequest = try self.messageRequest(for: request)
        let inputTokens = try await client.countInputTokens(messageRequest)
        let outputTokens = GenerationPrompt.cardsWanted(request) * Self.tokensPerCard
        return GenerationEstimate(
            inputTokens: inputTokens, outputTokens: outputTokens,
            cost: messageRequest.model.cost(inputTokens: inputTokens, outputTokens: outputTokens))
    }

    public func generate(_ request: GenerationRequest) async throws -> GenerationResult {
        let reply = try await client.complete(try messageRequest(for: request))
        let fields = try client.fields(GeneratedCards.self, in: reply)
        let cards = fields.cards.compactMap { suggestion(from: $0, for: request) }
        return GenerationResult(cards: cards, unusable: fields.cards.count - cards.count)
    }

    private func messageRequest(for request: GenerationRequest) throws -> AnthropicClient.Request {
        AnthropicClient.Request(
            system: GenerationPrompt.system, content: try GenerationPrompt.content(for: request),
            schema: GenerationPrompt.replySchema(for: request.kinds), model: settings.generationModel,
            maxTokens: Self.maxReplyTokens, isStreamed: true)
    }

    /// The card as a suggestion, or nil if it is not a valid card. Page numbers become the whole document's, and
    /// outcome positions that do not exist are dropped.
    private func suggestion(from card: GeneratedCard, for request: GenerationRequest) -> SuggestedCard? {
        let content: CardContent
        switch card.cardType {
        case "multiple_choice":
            let options = card.options.map { ChoiceOption(text: $0.trimmed) }
            guard options.indices.contains(card.correctIndex) else { return nil }
            content = .multipleChoice(
                prompt: card.question.trimmed, options: options, correctOptionID: options[card.correctIndex].id)
        case "written":
            content = .freeText(
                prompt: card.question.trimmed, referenceAnswer: card.referenceAnswer.trimmed,
                gradingNotes: card.gradingNotes.trimmedOrNil)
        default:
            return nil
        }
        guard Card(deckID: UUID(), content: content, createdAt: .now).validationIssues().isEmpty else { return nil }

        let lastPage = request.pages.count
        let first = min(max(card.firstPage, 1), lastPage)
        let last = min(max(card.lastPage, first), lastPage)
        let offset = request.pages.lowerBound - 1
        return SuggestedCard(
            content: content, explanation: card.explanation.trimmedOrNil, pages: (first + offset)...(last + offset),
            outcomeIndices: card.outcomeIndices.filter(request.learningOutcomes.indices.contains))
    }
}

/// The cards the model writes as its reply text.
private struct GeneratedCards: Decodable {
    let cards: [GeneratedCard]
}

private struct GeneratedCard: Decodable {
    let cardType: String
    let question: String
    let options: [String]
    let correctIndex: Int
    let referenceAnswer: String
    let gradingNotes: String
    let explanation: String
    let firstPage: Int
    let lastPage: Int
    let outcomeIndices: [Int]
}
