public import Domain
public import Foundation
public import Observation
import Scheduling

/// A card as shown to the user. Multiple-choice options are in a fresh random order each time.
public struct Question: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case multipleChoice(options: [ChoiceOption], correctOptionID: UUID)
        case freeText(referenceAnswer: String)
    }

    public let card: Card
    public let kind: Kind

    public var prompt: String { card.content.prompt }

    public var options: [ChoiceOption] {
        if case .multipleChoice(let options, _) = kind { options } else { [] }
    }

    public var correctOptionID: UUID? {
        if case .multipleChoice(_, let correctOptionID) = kind { correctOptionID } else { nil }
    }

    init(card: Card) {
        self.card = card
        switch card.content {
        case .multipleChoice(_, let options, let correctOptionID):
            kind = .multipleChoice(options: options.shuffled(), correctOptionID: correctOptionID)
        case .freeText(_, let referenceAnswer, _):
            kind = .freeText(referenceAnswer: referenceAnswer)
        }
    }
}

/// A written answer, and how grading it went.
public enum WrittenAnswer: Equatable, Sendable {
    case graded(text: String, grade: Grade)
    /// Grading failed, for the reason in `problem`.
    case ungraded(text: String, problem: String)

    public var text: String {
        switch self {
        case .graded(let text, _), .ungraded(let text, _): text
        }
    }

    public var grade: Grade? {
        if case .graded(_, let grade) = self { grade } else { nil }
    }
}

@MainActor
@Observable
public final class StudySessionViewModel: ErrorReporting {
    public enum Phase: Equatable {
        case setup
        case asking(Question)
        /// A written answer is being graded.
        case grading(Question, answer: String)
        /// A written answer has been graded (or grading failed) and the user has yet to accept the result.
        case reviewing(Question, WrittenAnswer)
        /// The answer is shown. `chosen` is nil when the user chose "I don't know".
        case revealed(Question, chosen: UUID?, outcome: ReviewOutcome)
        case finished
    }

    public struct Results: Equatable {
        public var correct = 0
        public var incorrect = 0
        public var dontKnow = 0
        public var total: Int { correct + incorrect + dontKnow }
    }

    public private(set) var phase = Phase.setup
    public private(set) var results = Results()
    /// When the next card in this session's scope falls due, once the session is over.
    public private(set) var nextDue: Date?
    /// The decks and tags the user can choose to study.
    public private(set) var availableDecks: [Deck] = []
    public var scope = StudyScope.allDecks
    /// Practice goes through every card in scope, due or not, in a random order, and saves nothing: schedules,
    /// history and progress stay as they were.
    public var isPractice = false
    public var sessionSize: Int {
        didSet { settings.sessionSize = sessionSize }
    }

    public var newCardLimit: Int {
        didSet { settings.newCardLimit = newCardLimit }
    }
    public var errorMessage: String?

    /// The multiple-choice card just answered correctly has been answered correctly often enough to offer making it
    /// written, where the answer is recalled rather than recognised (see `isReadyToBeWritten`).
    public private(set) var offersWrittenVersion = false
    /// How many correct session answers in a row make a multiple-choice card ready to be written.
    static let correctAnswersBeforeWritten = 3

    /// How many answers have been given, and how many cards this session will need, retries included.
    public private(set) var answered = 0
    public private(set) var totalCards = 0

    private let decks: any DeckRepository
    private let cards: any CardRepository
    private let reviews: any ReviewRepository
    private let grader: any AnswerGrader
    private let clock: any AppClock
    private let settings: StudySettings
    private let dismissals: Dismissals
    private let ambientSettings: AmbientSettings
    private let fsrs = FSRS()

    private var queue: [Card] = []
    private var states: [UUID: MemoryState] = [:]
    private var outcomeTexts: [UUID: String] = [:]
    private var cardIDsInScope: Set<UUID> = []
    private var scopedDecks: [Deck] = []
    private var examDates: [UUID: Date] = [:]
    private var retried: Set<UUID> = []
    private var shownAt = Date.distantPast
    /// Seconds from the card appearing to a written answer being submitted (not including grading or reading).
    private var writtenSeconds = 0.0
    /// True while a written answer is being saved, so a second click cannot save it twice.
    private var isSavingWritten = false

    public init(environment: AppEnvironment) {
        settings = environment.studySettings
        dismissals = environment.dismissals
        ambientSettings = environment.ambientSettings
        sessionSize = environment.studySettings.sessionSize
        newCardLimit = environment.studySettings.newCardLimit
        decks = environment.decks
        cards = environment.cards
        reviews = environment.reviews
        grader = environment.grader
        clock = environment.clock
    }

    public var availableTags: [String] { Set(availableDecks.flatMap(\.tags)).sorted() }

    public func loadChoices() async {
        await attempt { availableDecks = try await activeDecks() }
    }

    /// Builds the queue for the chosen scope and shows the first card.
    public func start() async {
        await attempt {
            let studyable = try await studyableCards()
            states = try await reviews.memoryStates()
            cardIDsInScope = Set(studyable.map(\.id))
            queue =
                isPractice
                ? studyable.filter { !$0.suspended }.shuffled()
                : StudyQueue.build(
                    cards: studyable, states: states, at: clock.now, limit: sessionSize,
                    newCardLimit: StudyQueue.newCardLimit(
                        newCardLimit, decks: scopedDecks, cards: studyable, states: states, at: clock.now),
                    newCardsFirst: true, fsrs: fsrs)
            results = Results()
            retried = []
            answered = 0
            totalCards = queue.count
            showNextCard()
        }
    }

    public func restart() {
        phase = .setup
    }

    /// Ends the session now. A written answer that has been graded is saved first.
    public func endSession() async {
        if case .reviewing(_, .graded) = phase { await accept() }
        finish()
    }

    // MARK: Multiple choice

    public func choose(_ option: ChoiceOption) async {
        guard case .asking(let question) = phase, let correctOptionID = question.correctOptionID else { return }
        await reveal(question, chosen: option.id, outcome: option.id == correctOptionID ? .correct : .incorrect)
    }

    /// Available for both kinds of card. For a written card no grading is needed or paid for.
    public func dontKnow() async {
        guard case .asking(let question) = phase else { return }
        await reveal(question, chosen: nil, outcome: .dontKnow)
    }

    /// The user would rather keep the card multiple choice for now: it is offered again after as many more correct
    /// answers.
    public func declineWrittenVersion() {
        guard case .revealed(let question, _, _) = phase else { return }
        dismissals.dismiss(Dismissals.writtenVersionKey(question.card.id), at: clock.now)
        offersWrittenVersion = false
    }

    /// The card on screen has been made written, so the offer has been taken up.
    public func writtenVersionMade() {
        offersWrittenVersion = false
    }

    /// The deck the card on screen belongs to, for editing it.
    public func deck(of card: Card) -> Deck? {
        scopedDecks.first { $0.id == card.deckID }
    }

    public func next() {
        guard case .revealed = phase else { return }
        showNextCard()
    }

    // MARK: Written answers

    public func submitAnswer(_ text: String) async {
        guard case .asking(let question) = phase, case .freeText = question.kind, !text.isBlank else { return }
        writtenSeconds = clock.now.timeIntervalSince(shownAt)
        await grade(question, answer: text.trimmed)
    }

    /// Tries grading again after it failed.
    public func regrade() async {
        guard case .reviewing(let question, .ungraded(let text, _)) = phase else { return }
        await grade(question, answer: text)
    }

    /// Keeps the grader's verdict.
    public func accept() async {
        guard case .reviewing(let question, let answer) = phase, let grade = answer.grade else { return }
        await saveWritten(question, answer, rating: Rating(score: grade.score), overridden: false)
    }

    /// Replaces a generous grade with the user's own verdict: they got it wrong.
    public func markWrong() async {
        guard case .reviewing(let question, let answer) = phase, answer.grade != nil else { return }
        await saveWritten(question, answer, rating: .again, overridden: true)
    }

    /// Judges the answer themself, when grading was not possible.
    public func selfGrade(_ rating: Rating) async {
        guard case .reviewing(let question, let answer) = phase, answer.grade == nil else { return }
        await saveWritten(question, answer, rating: rating, overridden: false)
    }

    // MARK: Helpers

    private func activeDecks() async throws -> [Deck] {
        try await decks.decks().filter { $0.status == .active }
    }

    private func studyableCards() async throws -> [Card] {
        let inScope = try await activeDecks().filter(scope.includes)
        scopedDecks = inScope
        examDates = Dictionary(uniqueKeysWithValues: inScope.compactMap { deck in deck.examDate.map { (deck.id, $0) } })
        outcomeTexts = Dictionary(
            inScope.flatMap(\.outcomes).map { ($0.id, $0.text) }, uniquingKeysWith: { first, _ in first })
        var result: [Card] = []
        for deck in inScope { result += try await cards.cards(deckID: deck.id) }
        return result
    }

    private func showNextCard() {
        offersWrittenVersion = false
        guard !queue.isEmpty else { return finish() }
        phase = .asking(Question(card: queue.removeFirst()))
        shownAt = clock.now
    }

    private func finish() {
        let now = clock.now
        let upcoming = states.filter { cardIDsInScope.contains($0.key) }.values.map(\.dueAt).filter { $0 > now }
        // Practice changes no schedule, so there is nothing new to say about when cards are next due.
        nextDue = isPractice ? nil : upcoming.min()
        phase = .finished
    }

    /// Shows the answer straight away, then saves the review. If saving fails the question is shown again.
    private func reveal(_ question: Question, chosen: UUID?, outcome: ReviewOutcome) async {
        let seconds = clock.now.timeIntervalSince(shownAt)
        let revealed = Phase.revealed(question, chosen: chosen, outcome: outcome)
        phase = revealed
        let saved = await save(question, outcome: outcome, rating: nil, seconds: seconds, chosen: chosen)
        if !saved, phase == revealed { phase = .asking(question) }
        if saved, outcome == .correct, !isPractice, await isReadyToBeWritten(question.card), phase == revealed {
            offersWrittenVersion = true
        }
    }

    /// Whether the card's last few session answers were all correct, counting only those since the user last said
    /// Not Now to making it written. An error reading the history means no offer, as nothing is lost by waiting.
    private func isReadyToBeWritten(_ card: Card) async -> Bool {
        guard case .multipleChoice = card.content,
            let events = try? await reviews.events(deckID: card.deckID)
        else { return false }
        let since = dismissals.dismissedAt(Dismissals.writtenVersionKey(card.id)) ?? .distantPast
        let recent = events.filter { $0.cardID == card.id && $0.mode == .session && $0.reviewedAt > since }
            .suffix(Self.correctAnswersBeforeWritten)
        return recent.count == Self.correctAnswersBeforeWritten && recent.allSatisfy { $0.outcome == .correct }
    }

    private func grade(_ question: Question, answer: String) async {
        phase = .grading(question, answer: answer)
        let request = GradingRequest(
            prompt: question.prompt, referenceAnswer: referenceAnswer(for: question),
            gradingNotes: gradingNotes(for: question),
            learningOutcomes: question.card.outcomeIDs.compactMap { outcomeTexts[$0] }, answer: answer)
        let result: WrittenAnswer
        do {
            result = .graded(text: answer, grade: try await grader.grade(request))
        } catch {
            result = .ungraded(text: answer, problem: Self.message(for: error))
        }
        // The user may have ended the session while grading was under way.
        if phase == .grading(question, answer: answer) { phase = .reviewing(question, result) }
    }

    private func saveWritten(_ question: Question, _ answer: WrittenAnswer, rating: Rating, overridden: Bool) async {
        guard !isSavingWritten else { return }
        isSavingWritten = true
        defer { isSavingWritten = false }
        let reviewing = Phase.reviewing(question, answer)
        let written = FreeTextAnswer(text: answer.text, grade: answer.grade, overridden: overridden)
        let outcome: ReviewOutcome = rating == .again ? .incorrect : .correct
        let saved = await save(
            question, outcome: outcome, rating: rating, seconds: writtenSeconds, chosen: nil, writtenAnswer: written)
        if saved, phase == reviewing { showNextCard() }
    }

    /// Records the review, moves the card's schedule on, and updates the session. Returns false if it could not be
    /// saved. A nil `rating` means: rate by the outcome and how quickly it was answered (multiple choice). In
    /// practice nothing is recorded; only the session's tally and retries change.
    private func save(
        _ question: Question, outcome: ReviewOutcome, rating: Rating?, seconds: TimeInterval, chosen: UUID?,
        writtenAnswer: FreeTextAnswer? = nil
    ) async -> Bool {
        let card = question.card
        let now = clock.now
        let rating = rating ?? outcome.rating(responseTime: seconds)
        let newState = fsrs.review(states[card.id], rating: rating, at: now, examDate: examDates[card.deckID])
        let event = ReviewEvent(
            cardID: card.id, deckID: card.deckID, reviewedAt: now, mode: .session, outcome: outcome, rating: rating,
            responseTime: seconds, selectedOptionID: chosen, freeText: writtenAnswer)
        if !isPractice {
            guard await attempt({ try await reviews.record(event, state: newState) }) else { return false }
            states[card.id] = newState
        }
        // Answered, a card is no longer one being put off in ambient mode.
        ambientSettings.clearPutOffs(card.id)
        answered += 1
        switch outcome {
        case .correct: results.correct += 1
        case .incorrect: results.incorrect += 1
        case .dontKnow: results.dontKnow += 1
        }
        if rating == .again, retried.insert(card.id).inserted {
            queue.append(card)
            totalCards += 1
        }
        return true
    }

    private func referenceAnswer(for question: Question) -> String {
        if case .freeText(let reference) = question.kind { reference } else { "" }
    }

    private func gradingNotes(for question: Question) -> String? {
        if case .freeText(_, _, let notes) = question.card.content { notes } else { nil }
    }
}
