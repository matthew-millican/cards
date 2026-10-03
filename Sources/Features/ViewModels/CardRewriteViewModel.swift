public import Domain
import Foundation
public import Observation
public import Scheduling

/// One difference between a card and its suggested rewrite.
public struct CardDifference: Identifiable, Equatable, Sendable {
    public let title: String
    public let before: String
    public let after: String
    public var isChanged: Bool { before != after }
    public var id: String { title }

    /// Every part of the card that the rewrite could change, whether or not it did.
    public static func between(_ old: Card, _ new: Card) -> [CardDifference] {
        var rows = [CardDifference(title: "Question", before: old.content.prompt, after: new.content.prompt)]
        switch (old.content, new.content) {
        case (.multipleChoice(_, let oldOptions, let oldCorrect), .multipleChoice(_, let newOptions, let newCorrect)):
            for position in 0..<max(oldOptions.count, newOptions.count) {
                rows.append(
                    CardDifference(
                        title: "Option \(position + 1)",
                        before: describe(oldOptions, position, correct: oldCorrect),
                        after: describe(newOptions, position, correct: newCorrect)))
            }
        case (.freeText(_, let oldReference, let oldNotes), .freeText(_, let newReference, let newNotes)):
            rows.append(CardDifference(title: "Reference answer", before: oldReference, after: newReference))
            rows.append(CardDifference(title: "Grading notes", before: oldNotes ?? "None", after: newNotes ?? "None"))
        default:
            break
        }
        rows.append(
            CardDifference(title: "Explanation", before: old.explanation ?? "None", after: new.explanation ?? "None"))
        return rows
    }

    private static func describe(_ options: [ChoiceOption], _ position: Int, correct: UUID) -> String {
        guard options.indices.contains(position) else { return "None" }
        return (options[position].id == correct ? "✓ " : "") + options[position].text
    }
}

/// Asking the AI for a better version of a problem card, and applying it if the user accepts.
@MainActor
@Observable
public final class CardRewriteViewModel: ViewModel {
    public enum Phase: Equatable {
        case idle
        case loading
        case proposed(CardRewrite)
    }

    public let health: CardHealth
    public private(set) var phase = Phase.idle
    /// Whether to forget the card's schedule when the rewrite is used. It starts as the AI's view of whether the
    /// meaning changed, and the user has the final say.
    public var startsOver = false
    public var errorMessage: String?
    /// True once the rewrite has been saved.
    public private(set) var isApplied = false

    let changes: ChangeTracker
    private let deck: Deck
    private let cards: any CardRepository
    private let reviews: any ReviewRepository
    private let improver: any CardImprover
    private let clock: any AppClock

    public init(health: CardHealth, deck: Deck, environment: AppEnvironment, changes: ChangeTracker) {
        self.health = health
        self.deck = deck
        self.changes = changes
        cards = environment.cards
        reviews = environment.reviews
        improver = environment.improver
        clock = environment.clock
    }

    public func suggest() async {
        phase = .loading
        let request = RewriteRequest(
            card: health.card,
            learningOutcomes: deck.outcomes.filter { health.card.outcomeIDs.contains($0.id) }.map(\.text),
            evidence: Self.evidence(for: health))
        var rewrite: CardRewrite?
        await attempt { rewrite = try await improver.suggestRewrite(for: request) }
        guard let rewrite else {
            phase = .idle
            return
        }
        startsOver = rewrite.changesMeaning
        phase = .proposed(rewrite)
    }

    public func discard() {
        phase = .idle
    }

    /// Saves the suggested wording, and forgets the card's schedule if `startsOver`.
    public func apply() async {
        guard case .proposed(let rewrite) = phase else { return }
        var card = rewrite.card
        card.updatedAt = clock.now
        isApplied = await mutate {
            try await cards.save(card)
            if startsOver { try await reviews.resetSchedule(cardID: card.id) }
        }
    }

    /// How the card has gone, in plain sentences for the AI.
    static func evidence(for health: CardHealth) -> [String] {
        let percent = FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(0))
        var lines = [
            """
            Reviewed \(health.reviews) times, and answered correctly in \(health.accuracy.formatted(percent)) of the \
            recent ones
            """,
            "\(health.lapses) times it was answered badly after being answered well",
        ]
        if health.dontKnowShare > 0 {
            lines.append("\"I don't know\" was the answer in \(health.dontKnowShare.formatted(percent)) of the reviews")
        }
        if let option = health.commonWrongOption {
            lines.append("The wrong option chosen most often: \"\(option.text)\"")
        }
        if let point = health.commonMissedPoint { lines.append("The point most often missed: \"\(point)\"") }
        return lines
    }
}
