public import Domain
public import Foundation
import Grading
public import Observation
import Scheduling

/// The Curriculum Checker: checks chosen decks against an exam revision guide with the AI, and shows what the cards
/// cover, what they miss and what needs more work. The latest check is kept, to reopen without paying again.
@MainActor
@Observable
public final class CurriculumCheckerViewModel: ErrorReporting {
    public enum Phase: Equatable {
        /// The latest check is shown.
        case report
        /// A guide and decks are being chosen.
        case choosing
        case estimating
        /// The cost is known, and the check can be run.
        case estimated(GenerationEstimate)
        case checking
    }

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

    /// A topic of the latest check, with its cards as they are now and how well they are remembered.
    public struct TopicRow: Identifiable, Sendable {
        public let id: Int
        public let topic: CurriculumCheck.Topic
        public let cards: [Card]
        /// The cards' average chance of being recalled now; nil without cards.
        public let recall: Double?
        public let group: Group
    }

    /// A topic whose cards are recalled less often than this, on average, needs work: the same measure as a learning
    /// outcome's "% remembered".
    public static let needsWorkBelow = 0.6
    /// More than this is too much to send in one request.
    static let maxInputTokens = 400_000

    public private(set) var phase = Phase.choosing
    public private(set) var check: CurriculumCheck?
    /// The decks that can be checked: the active ones.
    public private(set) var decks: [Deck] = []
    public var chosenDeckIDs: Set<UUID> = [] { didSet { choicesChanged() } }
    /// The guide chosen for a new check, and its file's name.
    public private(set) var guide: CurriculumGuide?
    public private(set) var guideName: String?
    public var errorMessage: String?

    private let checker: any CurriculumChecker
    private let checks: CurriculumChecks
    private let deckRepository: any DeckRepository
    private let cardRepository: any CardRepository
    private let reviews: any ReviewRepository
    private let settings: GradingSettings
    private let clock: any AppClock
    /// Every card of the active decks, by id, and how likely each is to be recalled now.
    private var cardsByID: [UUID: Card] = [:]
    private var recall: [UUID: Double] = [:]
    /// The cards sent with the request being estimated or run, by their number in it.
    private var sentCards: [Int: UUID] = [:]

    public init(environment: AppEnvironment) {
        checker = environment.curriculumChecker
        checks = environment.curriculumChecks
        deckRepository = environment.decks
        cardRepository = environment.cards
        reviews = environment.reviews
        settings = environment.gradingSettings
        clock = environment.clock
    }

    /// Reads the decks, their cards and how well they are remembered, and the latest check. Shows the check if there
    /// is one, and otherwise starts a new one with every deck chosen.
    public func load() async {
        await attempt {
            decks = try await deckRepository.decks().filter { $0.status == .active }
            var cards: [Card] = []
            var events: [ReviewEvent] = []
            for deck in decks {
                cards += try await cardRepository.cards(deckID: deck.id).filter { !$0.suspended }
                events += try await reviews.events(deckID: deck.id)
            }
            cardsByID = Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0) })
            events.sort { $0.reviewedAt < $1.reviewedAt }
            recall = CardRecall.estimates(
                for: cards, states: try await reviews.memoryStates(), events: events, now: clock.now)
            check = try checks.latest()
        }
        if check == nil { newCheck() } else { phase = .report }
    }

    // MARK: Choosing

    /// Starts a new check, with every deck chosen and no guide yet.
    public func newCheck() {
        guide = nil
        guideName = nil
        chosenDeckIDs = Set(decks.map(\.id))
        phase = .choosing
    }

    /// Goes back to the latest check without running a new one.
    public func showReport() {
        guard check != nil else { return }
        phase = .report
    }

    /// Uses the guide in the file at `url`, or says why it cannot be used.
    public func chooseGuide(at url: URL) {
        do {
            guide = try CurriculumGuideFile.read(url)
            guideName = url.deletingPathExtension().lastPathComponent
            choicesChanged()
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    /// Checks the latest check's guide against its decks again, as they are now, starting with the cost.
    public func checkAgain() async {
        guard let check else { return }
        do {
            guide = try checks.guide()
        } catch {
            errorMessage = Self.message(for: error)
            return
        }
        guideName = guide == nil ? nil : check.guideName
        chosenDeckIDs = Set(check.deckIDs).intersection(decks.map(\.id))
        phase = .choosing
        await estimate()
    }

    public var canEstimate: Bool { guide != nil && !chosenDeckIDs.isEmpty && !isWorking }

    public var isWorking: Bool {
        switch phase {
        case .estimating, .checking: true
        case .report, .choosing, .estimated: false
        }
    }

    // MARK: Checking

    /// What is left of this month's AI limit, in US dollars.
    public var remainingBudget: Double { max(0, settings.monthlyCap - settings.spent(inMonthOf: clock.now)) }

    public var isAffordable: Bool {
        guard case .estimated(let estimate) = phase else { return false }
        return estimate.cost <= remainingBudget
    }

    /// Works out what the check will cost, with the API's free counting. A request too large to send is refused.
    public func estimate() async {
        guard let request = request() else { return }
        phase = .estimating
        do {
            let estimate = try await checker.estimate(request)
            guard estimate.inputTokens <= Self.maxInputTokens else {
                phase = .choosing
                errorMessage = "The chosen decks have too many cards to check at once. Choose fewer decks."
                return
            }
            phase = .estimated(estimate)
        } catch {
            phase = .choosing
            errorMessage = Self.message(for: error)
        }
    }

    /// Runs the check, keeps it as the latest, and shows it.
    public func runCheck() async {
        guard case .estimated = phase, let guide, let request = request() else { return }
        phase = .checking
        do {
            let reply = try await checker.check(request)
            let check = CurriculumCheck(
                checkedAt: clock.now, guideName: guideName ?? "Revision guide", deckIDs: Array(chosenDeckIDs),
                summary: reply.summary, topics: reply.topics.map(topic))
            try checks.save(check, guide: guide)
            self.check = check
            phase = .report
        } catch {
            phase = .choosing
            errorMessage = Self.message(for: error)
        }
    }

    /// The chosen decks' cards, numbered, with the guide; nil without a guide or a deck.
    private func request() -> CurriculumCheckRequest? {
        guard let guide, !chosenDeckIDs.isEmpty else { return nil }
        var number = 0
        sentCards = [:]
        let entries = decks.filter { chosenDeckIDs.contains($0.id) }.map { deck in
            let cards = cardsByID.values.filter { $0.deckID == deck.id }.sorted { $0.createdAt < $1.createdAt }
            return CurriculumCheckRequest.DeckEntry(
                title: deck.title, outcomes: deck.outcomes.map(\.text),
                cards: cards.map { card in
                    number += 1
                    sentCards[number] = card.id
                    return CurriculumCheckRequest.CardEntry(
                        number: number, question: card.content.prompt, answer: Self.answer(of: card))
                })
        }
        return CurriculumCheckRequest(guide: guide, decks: entries)
    }

    /// A topic of the reply, its cards named by id. Card numbers the reply invents are dropped; a topic left
    /// without cards is missing.
    private func topic(_ reply: CurriculumReply.Topic) -> CurriculumCheck.Topic {
        let cardIDs = reply.cardNumbers.compactMap { sentCards[$0] }
        return CurriculumCheck.Topic(
            title: reply.title, section: reply.section, coverage: cardIDs.isEmpty ? .missing : reply.coverage,
            cardIDs: cardIDs, note: reply.note)
    }

    private static func answer(of card: Card) -> String {
        switch card.content {
        case .multipleChoice(_, let options, let correctID): options.first { $0.id == correctID }?.text ?? ""
        case .freeText(_, let reference, _): reference
        }
    }

    private func choicesChanged() {
        if case .estimated = phase { phase = .choosing }
    }

    // MARK: The report

    /// The latest check's topics with their cards as they are now (cards deleted since are left out), grouped
    /// Missing, Partly covered, Needs work, Covered, each in the guide's order. Empty groups are left out.
    public var groups: [(group: Group, topics: [TopicRow])] {
        guard let check else { return [] }
        let rows = check.topics.enumerated().map { index, topic in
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
        return Group.allCases.compactMap { group in
            let topics = rows.filter { $0.group == group }
            return topics.isEmpty ? nil : (group, topics)
        }
    }

    /// The decks of the latest check that still exist.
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
}
