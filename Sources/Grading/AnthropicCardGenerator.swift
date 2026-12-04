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
        let outputTokens = request.cardsWanted * Self.tokensPerCard
        return GenerationEstimate(
            inputTokens: inputTokens, outputTokens: outputTokens,
            cost: messageRequest.model.cost(inputTokens: inputTokens, outputTokens: outputTokens))
    }

    public func generate(_ request: GenerationRequest) async throws -> GenerationResult {
        let reply = try await client.complete(try messageRequest(for: request))
        let fields = try client.fields(GeneratedCards.self, in: reply)
        var cards: [SuggestedCard] = []
        var leftOut: [String] = []
        for card in fields.cards {
            switch suggestion(from: card, for: request) {
            case .success(let suggestion): cards.append(suggestion)
            case .failure(let reason): leftOut.append(reason.text)
            }
        }
        return GenerationResult(cards: cards, leftOut: leftOut)
    }

    private func messageRequest(for request: GenerationRequest) throws -> AnthropicClient.Request {
        AnthropicClient.Request(
            system: GenerationPrompt.system, content: try GenerationPrompt.content(for: request),
            schema: GenerationPrompt.replySchema(for: request.kinds), model: settings.generationModel,
            maxTokens: Self.maxReplyTokens, isStreamed: true)
    }

    /// The card as a suggestion, or why it is not a valid card. Page numbers become the whole document's, and
    /// outcome positions that do not exist are dropped.
    private func suggestion(
        from card: GeneratedCard, for request: GenerationRequest
    ) -> Result<SuggestedCard, LeftOut> {
        let content: CardContent
        switch card.cardType {
        case "multiple_choice":
            let options = card.options.map { ChoiceOption(text: $0.trimmed) }
            guard options.indices.contains(card.correctIndex) else { return .failure(.issue(.noCorrectOption)) }
            content = .multipleChoice(
                prompt: Self.text(card.question, with: card.questionChart), options: options,
                correctOptionID: options[card.correctIndex].id)
        case "written":
            content = .freeText(
                prompt: Self.text(card.question, with: card.questionChart),
                referenceAnswer: card.referenceAnswer.trimmed,
                gradingNotes: card.gradingNotes.trimmedOrNil)
        default:
            return .failure(.unknownKind)
        }
        if let issue = Card(deckID: UUID(), content: content, createdAt: .now).validationIssues().first {
            return .failure(.issue(issue))
        }

        let lastPage = request.pages.count
        let first = min(max(card.firstPage, 1), lastPage)
        let last = min(max(card.lastPage, first), lastPage)
        let offset = request.pages.lowerBound - 1
        return .success(
            SuggestedCard(
                content: content, explanation: Self.text(card.explanation, with: card.explanationChart).trimmedOrNil,
                pages: (first + offset)...(last + offset),
                outcomeIndices: card.outcomeIndices.filter(request.learningOutcomes.indices.contains)))
    }
}

extension AnthropicCardGenerator {
    /// The text with its chart, if any, as a chart block beneath it. A chart that breaks the rules that keep it
    /// readable is left out, and the card kept without it.
    static func text(_ text: String, with chart: ChartSpec?) -> String {
        let text = text.trimmed
        guard let chart, chart.problem == nil else { return text }
        return text.isEmpty ? chart.block : "\(text)\n\n\(chart.block)"
    }
}

/// Why a suggestion was not a valid card, as it is told to the user: "1 suggestion was left out: it had no correct
/// option."
private enum LeftOut: Error {
    case unknownKind
    case issue(ValidationIssue)

    var text: String {
        switch self {
        case .unknownKind: "it was neither a multiple-choice nor a written card"
        case .issue(.promptEmpty): "it had no question"
        case .issue(.tooFewOptions): "it had too few options"
        case .issue(.tooManyOptions): "it had too many options"
        case .issue(.optionEmpty): "an option was blank"
        case .issue(.duplicateOptions): "two options were the same"
        case .issue(.noCorrectOption): "it had no correct option"
        case .issue(.referenceAnswerEmpty): "it had no reference answer"
        case .issue: "it was not a valid card"
        }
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
    let questionChart: ChartSpec?
    let explanationChart: ChartSpec?
}
