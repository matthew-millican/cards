public import Domain
public import Foundation
import Grading
public import Observation

/// A new curriculum check: a guide and decks are chosen, the cost worked out, and the check run with the AI and kept.
@MainActor
@Observable
public final class NewCurriculumCheckViewModel: ViewModel {
    public enum Phase: Equatable {
        /// A guide and decks are being chosen.
        case choosing
        case estimating
        /// The cost is known, and the check can be run.
        case estimated(GenerationEstimate)
        case checking
    }

    /// More than this is too much to send in one request.
    static let maxInputTokens = 400_000

    public private(set) var phase = Phase.choosing
    /// The decks that can be checked: the active ones.
    public private(set) var decks: [Deck] = []
    public var chosenDeckIDs: Set<UUID> = [] { didSet { choicesChanged() } }
    /// Tags whose decks are chosen; none chooses every deck.
    public private(set) var chosenTags: Set<String> = []
    public private(set) var guide: CurriculumGuide?
    /// The guide's file name.
    public private(set) var guideName: String?
    public var errorMessage: String?
    let changes: ChangeTracker

    private let checker: any CurriculumChecker
    private let checks: any CurriculumCheckRepository
    private let deckRepository: any DeckRepository
    private let cardRepository: any CardRepository
    private let settings: GradingSettings
    private let clock: any AppClock
    /// The check this one repeats, with the same guide and decks; nil for a new guide.
    private let repeatedCheckID: UUID?
    /// The saved guide being checked again, which the new check shares; nil for a guide chosen from a file.
    private var savedGuideID: UUID?
    /// The chosen decks' cards, by deck id.
    private var cards: [UUID: [Card]] = [:]
    /// The cards sent with the request being estimated or run, by their number in it.
    private var sentCards: [Int: UUID] = [:]

    public init(repeating checkID: UUID? = nil, environment: AppEnvironment, changes: ChangeTracker) {
        repeatedCheckID = checkID
        self.changes = changes
        checker = environment.curriculumChecker
        checks = environment.curriculumChecks
        deckRepository = environment.decks
        cardRepository = environment.cards
        settings = environment.gradingSettings
        clock = environment.clock
    }

    /// Reads the active decks, every one chosen. Checking again starts from the same guide and decks, as they are
    /// now, and works out the cost straight away.
    public func load() async {
        let loaded = await attempt {
            decks = try await deckRepository.decks().filter { $0.status == .active }
            for deck in decks {
                cards[deck.id] = try await cardRepository.cards(deckID: deck.id).filter { !$0.suspended }
            }
        }
        chosenDeckIDs = Set(decks.map(\.id))
        guard loaded, let repeatedCheckID else { return }
        let repeated = await attempt {
            guard let check = try await checks.curriculumChecks().first(where: { $0.id == repeatedCheckID }),
                let guide = try await checks.curriculumGuide(id: check.guideID)
            else {
                throw AppError.validation("This check's guide is no longer there. Choose the guide again.")
            }
            self.guide = guide
            guideName = check.guideName
            savedGuideID = check.guideID
            chosenDeckIDs = Set(check.deckIDs).intersection(decks.map(\.id))
        }
        if repeated { await estimate() }
    }

    /// The active decks' tags, in alphabetical order.
    public var tags: [String] { Set(decks.flatMap(\.tags)).sorted() }

    /// Chooses or unchooses `tag`, then chooses the decks with any of the chosen tags, or every deck when none is.
    public func toggleTag(_ tag: String) {
        if chosenTags.contains(tag) { chosenTags.remove(tag) } else { chosenTags.insert(tag) }
        chosenDeckIDs = Set(decks.filter { chosenTags.isEmpty || !chosenTags.isDisjoint(with: $0.tags) }.map(\.id))
    }

    /// Uses the guide in the file at `url`, or says why it cannot be used.
    public func chooseGuide(at url: URL) {
        do {
            guide = try CurriculumGuideFile.read(url)
            guideName = url.deletingPathExtension().lastPathComponent
            savedGuideID = nil
            choicesChanged()
        } catch {
            errorMessage = Self.message(for: error)
        }
    }

    public var canEstimate: Bool { guide != nil && !chosenDeckIDs.isEmpty && !isWorking }

    public var isWorking: Bool {
        switch phase {
        case .estimating, .checking: true
        case .choosing, .estimated: false
        }
    }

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

    /// Runs the check and keeps it. Returns it, or nil if it failed, saying why.
    public func runCheck() async -> CurriculumCheck? {
        guard case .estimated = phase, let guide, let request = request() else { return nil }
        phase = .checking
        do {
            let reply = try await checker.check(request)
            let check = CurriculumCheck(
                checkedAt: clock.now, guideID: savedGuideID ?? UUID(), guideName: guideName ?? "Revision guide",
                deckIDs: Array(chosenDeckIDs), summary: reply.summary, topics: reply.topics.map(topic))
            try await checks.save(check, guide: savedGuideID == nil ? guide : nil)
            changes.didChange()
            return check
        } catch {
            phase = .choosing
            errorMessage = Self.message(for: error)
            return nil
        }
    }

    /// The chosen decks' cards, numbered, with the guide; nil without a guide or a deck.
    private func request() -> CurriculumCheckRequest? {
        guard let guide, !chosenDeckIDs.isEmpty else { return nil }
        var number = 0
        sentCards = [:]
        let entries = decks.filter { chosenDeckIDs.contains($0.id) }.map { deck in
            CurriculumCheckRequest.DeckEntry(
                title: deck.title, outcomes: deck.outcomes.map(\.text),
                cards: (cards[deck.id] ?? []).map { card in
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
}
