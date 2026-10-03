/// What the AI is given to improve a card that keeps being answered badly.
public struct RewriteRequest: Sendable {
    public var card: Card
    public var learningOutcomes: [String]
    /// Plain statements of how the card has gone, such as "Answered wrongly in 6 of the last 8 reviews".
    public var evidence: [String]

    public init(card: Card, learningOutcomes: [String], evidence: [String]) {
        self.card = card
        self.learningOutcomes = learningOutcomes
        self.evidence = evidence
    }
}

/// A suggested better version of a card. Nothing changes until the user accepts it.
public struct CardRewrite: Equatable, Sendable {
    /// The card as it would be after the change: the same card with new wording.
    public var card: Card
    /// Why the AI made the changes.
    public var rationale: String
    /// True if what is asked, or the right answer, is different, so earlier answers no longer say much about the card.
    public var changesMeaning: Bool
    /// Which model wrote it, and which version of the prompt it was given.
    public var model: String
    public var promptVersion: Int

    public init(card: Card, rationale: String, changesMeaning: Bool, model: String, promptVersion: Int) {
        self.card = card
        self.rationale = rationale
        self.changesMeaning = changesMeaning
        self.model = model
        self.promptVersion = promptVersion
    }
}

public protocol CardImprover: Sendable {
    /// Throws `AppError.grading` if no usable suggestion can be made.
    func suggestRewrite(for request: RewriteRequest) async throws -> CardRewrite
}
