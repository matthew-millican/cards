public import Domain
import Foundation

/// Suggests better versions of problem cards with the Anthropic Messages API, using the model and spend limit in
/// `GradingSettings`.
public struct AnthropicCardImprover: CardImprover {
    private let client: AnthropicClient

    /// `retryDelays` is how long to wait before each retry of a request that failed for a temporary reason.
    public init(
        keys: any APIKeyStore, settings: GradingSettings, http: any HTTPClient = URLSessionHTTPClient(),
        clock: any AppClock = SystemClock(), retryDelays: [Duration] = [.seconds(1), .seconds(3)]
    ) {
        client = AnthropicClient(keys: keys, settings: settings, http: http, clock: clock, retryDelays: retryDelays)
    }

    public func suggestRewrite(for request: RewriteRequest) async throws -> CardRewrite {
        let reply = try await client.complete(
            system: RewritePrompt.system, user: try RewritePrompt.userMessage(for: request),
            schema: RewritePrompt.replySchema(for: request.card.content.kind))
        let fields = try client.fields(RewriteFields.self, in: reply)
        return CardRewrite(
            card: try rewritten(request.card, with: fields), rationale: fields.rationale.trimmed,
            changesMeaning: fields.changesMeaning, model: reply.model.rawValue, promptVersion: RewritePrompt.version)
    }

    /// The card with the suggested wording, or `unusableResponse` if that is not a valid card of the same kind.
    private func rewritten(_ card: Card, with fields: RewriteFields) throws -> Card {
        var updated = card
        switch card.content {
        case .multipleChoice(_, let oldOptions, _):
            guard let texts = fields.options, let index = fields.correctIndex, texts.indices.contains(index) else {
                throw AppError.grading(.unusableResponse)
            }
            // Options keep their identity by position, so earlier answers still point at the option they meant.
            let options = texts.enumerated().map { position, text in
                ChoiceOption(id: oldOptions.indices.contains(position) ? oldOptions[position].id : UUID(), text: text)
            }
            updated.content = .multipleChoice(
                prompt: fields.prompt, options: options, correctOptionID: options[index].id)
        case .freeText:
            guard let reference = fields.referenceAnswer else { throw AppError.grading(.unusableResponse) }
            updated.content = .freeText(
                prompt: fields.prompt, referenceAnswer: reference, gradingNotes: fields.gradingNotes?.trimmedOrNil)
        }
        updated.explanation = fields.explanation.trimmedOrNil
        guard updated.validationIssues().isEmpty else { throw AppError.grading(.unusableResponse) }
        return updated
    }
}

/// The suggestion the model writes as its reply text. The fields that do not apply to the card's kind are absent.
private struct RewriteFields: Decodable {
    let prompt: String
    let options: [String]?
    let correctIndex: Int?
    let referenceAnswer: String?
    let gradingNotes: String?
    let explanation: String
    let rationale: String
    let changesMeaning: Bool
}
