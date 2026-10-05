public import Domain
public import Foundation

/// The limits that decide whether a card is a problem card (guideline §4.4).
public struct CardHealthThresholds: Equatable, Sendable, Codable {
    /// A lapse is an Again after the card had been answered well. This many make a leech.
    public var leechLapses = 4
    /// Accuracy is judged over the last few reviews, once there are at least this many.
    public var reviewsForAccuracy = 5
    public var recentReviews = 10
    public var poorAccuracy = 0.5
    /// Among the recent reviews, one wrong option chosen at least this many times, and in this share of the wrong
    /// answers, looks like a trap.
    public var trapChoices = 3
    public var trapShare = 0.6
    /// The grader noting the same missed point this many times in the recent reviews is a repeated mistake.
    public var repeatedMistakes = 3

    public init() {}
}

/// A card that keeps being answered badly, with the evidence and what is most likely to help.
public struct CardHealth: Identifiable, Equatable, Sendable {
    public enum Concern: Equatable, Sendable {
        case leech
        case poorAccuracy
        /// One wrong option is chosen again and again.
        case trapOption
        /// The grader keeps noting the same missed point.
        case repeatedMistake
    }

    public enum Advice: Equatable, Sendable {
        /// Mostly wrong answers: the wording may be misleading or ambiguous.
        case rewrite
        /// Mostly "I don't know": the card is hard or not yet taught, so help the explanation or split the card.
        case explainOrSplit
        /// A wrong option is attractive: check that it really is wrong.
        case checkOption
    }

    public let card: Card
    public let reviews: Int
    public let lapses: Int
    /// The share answered correctly over the last few reviews.
    public let accuracy: Double
    /// The share of all reviews where the user chose "I don't know".
    public let dontKnowShare: Double
    public let averageSeconds: Double
    /// The wrong option chosen most often, if one was chosen more than once.
    public let commonWrongOption: ChoiceOption?
    /// The point the grader most often noted as missed, if noted more than once.
    public let commonMissedPoint: String?
    public let concerns: [Concern]
    public let advice: Advice
    public var id: UUID { card.id }

    /// The cards that need attention, the worst first. `events` are reviews oldest first. Only reviews since a card
    /// was last edited count, so a reworded card is judged on how it does afterwards. Suspended cards and cards not
    /// reviewed since their last edit are left out.
    public static func flagged(
        cards: [Card], events: [ReviewEvent], thresholds: CardHealthThresholds = CardHealthThresholds()
    ) -> [CardHealth] {
        let eventsByCard = Dictionary(grouping: events, by: \.cardID)
        return cards.filter { !$0.suspended }
            .compactMap { card in
                let reviews = (eventsByCard[card.id] ?? []).filter { $0.reviewedAt >= card.updatedAt }
                return reviews.isEmpty ? nil : evaluate(card, reviews: reviews, thresholds)
            }
            .sorted { ($0.accuracy, -$0.lapses) < ($1.accuracy, -$1.lapses) }
    }

    /// Nil unless the card is a problem card.
    private static func evaluate(_ card: Card, reviews: [ReviewEvent], _ thresholds: CardHealthThresholds)
        -> CardHealth?
    {
        let recent = reviews.suffix(thresholds.recentReviews)
        let accuracy = Double(recent.count { $0.outcome == .correct }) / Double(recent.count)
        let lapses = zip(reviews, reviews.dropFirst()).count { $0.rating != .again && $1.rating == .again }
        let failures = reviews.count { $0.outcome != .correct }
        let dontKnows = reviews.count { $0.outcome == .dontKnow }
        let wrong = mostChosenWrongOption(of: card, in: Array(recent))
        let (missedPoint, missedTimes) = mostMissedPoint(in: Array(recent))

        var concerns: [Concern] = []
        if lapses >= thresholds.leechLapses { concerns.append(.leech) }
        if reviews.count >= thresholds.reviewsForAccuracy && accuracy < thresholds.poorAccuracy {
            concerns.append(.poorAccuracy)
        }
        let isTrap = wrong.times >= thresholds.trapChoices && wrong.share >= thresholds.trapShare
        if isTrap { concerns.append(.trapOption) }
        if missedTimes >= thresholds.repeatedMistakes { concerns.append(.repeatedMistake) }
        guard !concerns.isEmpty else { return nil }

        return CardHealth(
            card: card, reviews: reviews.count, lapses: lapses, accuracy: accuracy,
            dontKnowShare: Double(dontKnows) / Double(reviews.count),
            averageSeconds: reviews.map(\.responseTime).reduce(0, +) / Double(reviews.count),
            commonWrongOption: wrong.times > 1 ? wrong.option : nil,
            commonMissedPoint: missedTimes > 1 ? missedPoint : nil,
            concerns: concerns,
            advice: isTrap ? .checkOption : (dontKnows * 2 >= failures ? .explainOrSplit : .rewrite))
    }

    /// The wrong option chosen most often, how many times, and the share of wrong answers that was.
    private struct WrongOption {
        var option: ChoiceOption?
        var times = 0
        var share = 0.0
    }

    private static func mostChosenWrongOption(of card: Card, in reviews: [ReviewEvent]) -> WrongOption {
        let chosen = reviews.filter { $0.outcome == .incorrect }.compactMap(\.selectedOptionID)
        let counts = Dictionary(grouping: chosen, by: { $0 }).mapValues(\.count)
        guard let top = counts.max(by: { $0.value < $1.value }), case .multipleChoice(_, let options, _) = card.content
        else { return WrongOption() }
        return WrongOption(
            option: options.first { $0.id == top.key }, times: top.value,
            share: Double(top.value) / Double(chosen.count))
    }

    /// The point the grader noted as missed most often, and how many times.
    private static func mostMissedPoint(in reviews: [ReviewEvent]) -> (point: String?, times: Int) {
        let missed = reviews.compactMap(\.freeText?.grade).filter { Rating(score: $0.score) < .good }
            .flatMap(\.missingPoints)
        let counts = Dictionary(grouping: missed, by: { $0.trimmed.lowercased() }).mapValues(\.count)
        guard let top = counts.max(by: { $0.value < $1.value }) else { return (nil, 0) }
        return (missed.first { $0.trimmed.lowercased() == top.key }, top.value)
    }
}
