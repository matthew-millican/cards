public import Domain
public import Foundation
public import Observation

/// Reviewing the cards the AI suggested for a deck: keeping, discarding and editing them, then adding the kept
/// ones. Every change is saved to the deck's draft at once, so nothing is lost if the app quits.
@MainActor
@Observable
public final class SuggestedCardsViewModel: ViewModel {
    public enum Filter: String, CaseIterable, Sendable {
        case all
        case kept
        case discarded
        case problems
    }

    public let deck: Deck
    public private(set) var draft: SuggestionDraft
    public var filter = Filter.all
    public var errorMessage: String?
    /// True once the kept cards have been added, or the draft thrown away, so the review can close.
    public private(set) var isDone = false

    let changes: ChangeTracker
    private let cards: any CardRepository
    private let drafts: SuggestionDrafts
    private let clock: any AppClock
    /// The questions already in the deck, to spot suggestions that repeat them.
    private var existingQuestions: [String] = []

    public init(deck: Deck, draft: SuggestionDraft, environment: AppEnvironment, changes: ChangeTracker) {
        self.deck = deck
        self.draft = draft
        self.changes = changes
        cards = environment.cards
        drafts = environment.drafts
        clock = environment.clock
    }

    public func load() async {
        await attempt { existingQuestions = try await cards.cards(deckID: deck.id).map(\.content.prompt) }
    }

    public var visibleSuggestions: [Suggestion] {
        draft.suggestions.filter { suggestion in
            switch filter {
            case .all: true
            case .kept: suggestion.isKept
            case .discarded: !suggestion.isKept
            case .problems: !problems(with: suggestion).isEmpty
            }
        }
    }

    public var keptCount: Int { draft.suggestions.count { $0.isKept } }

    /// What may be wrong with a suggestion: a question the deck or an earlier suggestion already asks, or LaTeX
    /// that cannot be drawn. They are warnings: the user decides.
    public func problems(with suggestion: Suggestion) -> [String] {
        let question = suggestion.card.content.prompt
        let earlier = draft.suggestions.prefix { $0.id != suggestion.id }.map(\.card.content.prompt)
        var problems: [String] = []
        if existingQuestions.contains(where: { DuplicateCheck.isNearDuplicate($0, question) }) {
            problems.append("The deck already has a card like this.")
        } else if earlier.contains(where: { DuplicateCheck.isNearDuplicate($0, question) }) {
            problems.append("Another suggestion asks much the same.")
        }
        return problems + FormattingCheck.problems(in: suggestion.card)
    }

    public func setKept(_ isKept: Bool, for id: UUID) {
        guard let index = draft.suggestions.firstIndex(where: { $0.id == id }) else { return }
        draft.suggestions[index].isKept = isKept
        saveDraft()
    }

    /// Keeps or discards every suggestion shown under the current filter.
    public func setKeptForVisible(_ isKept: Bool) {
        let visible = Set(visibleSuggestions.map(\.id))
        for index in draft.suggestions.indices where visible.contains(draft.suggestions[index].id) {
            draft.suggestions[index].isKept = isKept
        }
        saveDraft()
    }

    /// Puts an edited card in place of its suggestion, and keeps it.
    public func replace(_ card: Card) {
        guard let index = draft.suggestions.firstIndex(where: { $0.id == card.id }) else { return }
        draft.suggestions[index] = Suggestion(card: card)
        saveDraft()
    }

    /// Adds every kept card to the deck in one go, then clears the draft. Nothing is added if any card cannot be.
    public func addKeptCards() async {
        let now = clock.now
        // A second apart, in the order suggested, so the deck lists them in that order.
        let kept = draft.suggestions.filter(\.isKept).enumerated().map { offset, suggestion in
            var card = suggestion.card
            card.createdAt = now.addingTimeInterval(Double(offset))
            card.updatedAt = card.createdAt
            return card
        }
        guard await mutate({ try await cards.saveAll(kept) }) else { return }
        finish()
    }

    /// Throws the suggestions away without adding any.
    public func discardDraft() {
        finish()
    }

    private func finish() {
        do {
            try drafts.remove(deckID: deck.id)
        } catch {
            errorMessage = "The suggestions were dealt with, but their draft could not be removed."
        }
        changes.didChange()
        isDone = true
    }

    private func saveDraft() {
        do {
            try drafts.save(draft)
        } catch {
            errorMessage = "Your choices could not be saved, so they may be lost if the app quits."
        }
    }
}

/// Spots questions that ask much the same thing, worded a little differently.
enum DuplicateCheck {
    /// The share of words two questions must have in common to count as the same question.
    static let sameWordsShare = 0.8

    static func isNearDuplicate(_ first: String, _ second: String) -> Bool {
        let firstWords = words(first)
        let secondWords = words(second)
        let all = firstWords.union(secondWords)
        guard !all.isEmpty else { return false }
        return Double(firstWords.intersection(secondWords).count) / Double(all.count) >= sameWordsShare
    }

    /// Words too common to tell questions apart: "a median" and "the median" ask the same.
    private static let ignoredWords: Set<String> = ["the", "and"]

    /// The question's words that tell it apart: lower-cased, without punctuation, short words or `ignoredWords`.
    private static func words(_ text: String) -> Set<String> {
        Set(
            text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
                .filter { $0.count > 2 && !ignoredWords.contains($0) })
    }
}
