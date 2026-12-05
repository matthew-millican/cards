public import Domain
public import Foundation
public import Observation
import Scheduling

/// A curriculum check's report: its topics with their cards as they are now, how well those are remembered, and
/// statistics about its coverage, including earlier checks of the same guide.
@MainActor
@Observable
public final class CurriculumReportViewModel: ErrorReporting {
    /// How a topic is shown: missing first, as that is what most needs doing.
    public enum Group: CaseIterable, Sendable {
        case missing
        case partial
        case needsWork
        case covered

        public var title: String {
            switch self {
            case .missing: "Missing"
            case .partial: "Partly covered"
            case .needsWork: "Needs work"
            case .covered: "Covered"
            }
        }
    }

    /// A topic with its cards as they are now and how well they are remembered.
    public struct TopicRow: Identifiable, Sendable {
        public let id: Int
        public let topic: CurriculumCheck.Topic
        public let cards: [Card]
        /// The cards' average chance of being recalled now; nil without cards.
        public let recall: Double?
        public let group: Group

        /// The topic's section without the guide's numbering: "2.1 Models" is "Models".
        public var section: String? {
            topic.section.map { String($0.trimmingPrefix(#/\d+(\.\d+)*[.):]?\s+/#)) }
        }
    }

    /// How many topics of all the guide, or of one of its sections, are in each group.
    public struct Coverage: Identifiable, Sendable {
        public let name: String
        public let counts: [Group: Int]
        public var id: String { name }
    }

    /// An earlier or later check of the same guide: how many of its topics the AI found covered, partly covered and
    /// missing.
    public struct PastCheck: Identifiable, Sendable {
        public let id: UUID
        public let checkedAt: Date
        public let counts: [CurriculumCoverage: Int]
    }

    /// A topic whose cards are recalled less often than this, on average, needs work: the same measure as a learning
    /// outcome's "% remembered".
    public static let needsWorkBelow = 0.6
    /// The name for all of a guide's topics, above its sections.
    static let allTopics = "All topics"

    public private(set) var check: CurriculumCheck?
    public private(set) var isMissing = false
    /// Every check of the same guide, by name, oldest first; this one among them.
    public private(set) var history: [PastCheck] = []
    public var errorMessage: String?

    private let checkID: UUID
    private let checks: any CurriculumCheckRepository
    private let deckRepository: any DeckRepository
    private let cardRepository: any CardRepository
    private let reviews: any ReviewRepository
    private let clock: any AppClock
    /// The decks that are not deleted, so a check names those it covered.
    private var decks: [Deck] = []
    /// The checked decks' cards, by id, and how likely each is to be recalled now.
    private var cardsByID: [UUID: Card] = [:]
    private var recall: [UUID: Double] = [:]

    public init(checkID: UUID, environment: AppEnvironment) {
        self.checkID = checkID
        checks = environment.curriculumChecks
        deckRepository = environment.decks
        cardRepository = environment.cards
        reviews = environment.reviews
        clock = environment.clock
    }

    public func load() async {
        await attempt {
            let all = try await checks.curriculumChecks()
            guard let check = all.first(where: { $0.id == checkID }) else {
                isMissing = true
                return
            }
            decks = try await deckRepository.decks()
            var cards: [Card] = []
            var events: [ReviewEvent] = []
            for deck in decks where check.deckIDs.contains(deck.id) {
                cards += try await cardRepository.cards(deckID: deck.id)
                events += try await reviews.events(deckID: deck.id)
            }
            cardsByID = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
            events.sort { $0.reviewedAt < $1.reviewedAt }
            recall = CardRecall.estimates(
                for: cards, states: try await reviews.memoryStates(), events: events, now: clock.now)
            history = all.filter { $0.guideName == check.guideName }.reversed().map(Self.pastCheck)
            self.check = check
        }
    }

    /// The check's topics, in the guide's order, with their cards as they are now (cards deleted since are left out).
    public var topics: [TopicRow] {
        guard let check else { return [] }
        return check.topics.enumerated().map { index, topic in
            let cards = topic.cardIDs.compactMap { cardsByID[$0] }
            let recall = CardRecall.average(of: cards.map(\.id), in: recall)
            let group: Group =
                if cards.isEmpty || topic.coverage == .missing {
                    .missing
                } else if let recall, recall < Self.needsWorkBelow {
                    .needsWork
                } else {
                    topic.coverage == .partial ? .partial : .covered
                }
            return TopicRow(id: index, topic: topic, cards: cards, recall: recall, group: group)
        }
    }

    /// The topics grouped Missing, Partly covered, Needs work, Covered, each in the guide's order. Empty groups are
    /// left out.
    public var groups: [(group: Group, topics: [TopicRow])] {
        let topics = topics
        return Group.allCases.compactMap { group in
            let members = topics.filter { $0.group == group }
            return members.isEmpty ? nil : (group, members)
        }
    }

    /// All the topics, then each of the guide's sections in its order, when it has more than one.
    public var coverage: [Coverage] {
        let topics = topics
        let all = Coverage(name: Self.allTopics, counts: Self.counts(of: topics))
        var sections: [String] = []
        for topic in topics {
            let section = topic.section ?? "Other"
            if !sections.contains(section) { sections.append(section) }
        }
        guard sections.count > 1 else { return [all] }
        return [all]
            + sections.map { section in
                Coverage(name: section, counts: Self.counts(of: topics.filter { ($0.section ?? "Other") == section }))
            }
    }

    /// The topics with cards, least remembered first.
    public var remembered: [TopicRow] {
        topics.filter { $0.recall != nil }.sorted { ($0.recall ?? 0) < ($1.recall ?? 0) }
    }

    /// The decks of the check that still exist.
    public var checkedDecks: [Deck] {
        guard let check else { return [] }
        return decks.filter { check.deckIDs.contains($0.id) }
    }

    /// How likely a card is to be recalled now, from 0 to 1.
    public func recall(of card: Card) -> Double {
        recall[card.id] ?? 0
    }

    public func deck(of card: Card) -> Deck? {
        decks.first { $0.id == card.deckID }
    }

    private static func counts(of topics: [TopicRow]) -> [Group: Int] {
        Dictionary(grouping: topics, by: \.group).mapValues(\.count)
    }

    private static func pastCheck(_ check: CurriculumCheck) -> PastCheck {
        PastCheck(
            id: check.id, checkedAt: check.checkedAt,
            counts: Dictionary(grouping: check.topics, by: \.coverage).mapValues(\.count))
    }
}
