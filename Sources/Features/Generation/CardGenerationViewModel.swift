public import Domain
import Foundation
import Grading
public import Observation

/// Making cards for a deck from a PDF: the user's choices, what it will cost, and the generation itself, a chunk of
/// pages at a time. Each chunk's suggestions are saved to the deck's draft as soon as they arrive.
@MainActor
@Observable
public final class CardGenerationViewModel: ErrorReporting {
    public enum Phase: Equatable {
        case choosing
        case estimating
        /// The cost is known, and generating can start.
        case estimated(GenerationEstimate)
        /// `pages` are being read; `finished` of `total` chunks are done.
        case generating(pages: ClosedRange<Int>, finished: Int, total: Int)
        /// Every chunk has been tried. The draft says what came of it.
        case finished
    }

    public let pdf: PDFImport
    public let deck: Deck
    public private(set) var phase = Phase.choosing
    /// The suggestions for the deck so far, including any left from an earlier import.
    public private(set) var draft: SuggestionDraft
    public var errorMessage: String?
    /// True once Stop is pressed: the pages being read are finished and kept, then generation ends.
    public private(set) var isStopping = false
    /// How many cards the latest run made, and why each suggestion it left out was not a valid card.
    public private(set) var madeInRun = 0
    public private(set) var leftOutInRun: [String] = []

    // The user's choices. Changing any of them means the estimate no longer applies.
    public var firstPage: Int { didSet { choicesChanged() } }
    public var lastPage: Int { didSet { choicesChanged() } }
    public var kinds = GenerationKinds.both { didSet { choicesChanged() } }
    public var amount = GenerationAmount.standard {
        didSet {
            // "Exactly" starts at what Standard would give for the pages chosen.
            if amount == .exactly && oldValue != .exactly {
                exactCount = GenerationAmount.exactly.cards(forPages: pages.count)
            }
            choicesChanged()
        }
    }
    /// The number of cards chosen with "Exactly".
    public var exactCount = 1 {
        didSet {
            if !Self.exactCounts.contains(exactCount) {
                exactCount = min(max(exactCount, Self.exactCounts.lowerBound), Self.exactCounts.upperBound)
            }
            choicesChanged()
        }
    }
    public static let exactCounts = 1...50
    /// Whether to aim the cards at the deck's learning outcomes. Only offered when the deck has some.
    public var aimsAtOutcomes: Bool { didSet { choicesChanged() } }
    public var guidance = "" { didSet { choicesChanged() } }

    private let generator: any CardGenerator
    private let drafts: SuggestionDrafts
    private let settings: GradingSettings
    private let clock: any AppClock
    /// The chunks the estimate was worked out for, which generating then sends, and with "Exactly", each chunk's
    /// share of the cards.
    private var estimatedChunks: [ClosedRange<Int>] = []
    private var exactShares: [ClosedRange<Int>: Int] = [:]

    public init(pdf: PDFImport, deck: Deck, environment: AppEnvironment) throws {
        self.pdf = pdf
        self.deck = deck
        generator = environment.generator
        drafts = environment.drafts
        settings = environment.gradingSettings
        clock = environment.clock
        firstPage = 1
        lastPage = pdf.pageCount
        aimsAtOutcomes = !deck.outcomes.isEmpty
        draft = try environment.drafts.draft(for: deck.id) ?? SuggestionDraft(deckID: deck.id)
        // Pages left from an earlier import belong to a PDF that is no longer open, so cannot be tried again.
        draft.failedPages = []
    }

    public var pages: ClosedRange<Int> { min(firstPage, lastPage)...max(firstPage, lastPage) }

    /// The suggestions waiting in the deck's draft, in words: "3 suggestions ready to review".
    public var suggestionCount: String { "\(draft.suggestions.count.counted("suggestion")) ready to review" }

    /// How many cards the chosen pages and amount ask for, in all.
    public var cardsWanted: Int { amount == .exactly ? exactCount : amount.cards(forPages: pages.count) }

    /// The page a typed number names, or nil if it is not a page of the PDF: 0, 601 in a 600-page file, or text.
    public func page(typed text: String) -> Int? {
        Int(text.trimmed).flatMap { pdf.allPages.contains($0) ? $0 : nil }
    }

    /// Puts the first and last page the right way round, once both are chosen: 300 to 200 means pages 200 to 300.
    public func orderPages() {
        if firstPage > lastPage { (firstPage, lastPage) = (lastPage, firstPage) }
    }

    /// What is left of this month's AI limit, in US dollars.
    public var remainingBudget: Double { max(0, settings.monthlyCap - settings.spent(inMonthOf: clock.now)) }

    /// Whether the estimated cost fits in what is left of this month's AI limit.
    public var isAffordable: Bool {
        guard case .estimated(let estimate) = phase else { return false }
        return estimate.cost <= remainingBudget
    }

    public var isWorking: Bool {
        switch phase {
        case .estimating, .generating: true
        case .choosing, .estimated, .finished: false
        }
    }

    /// Works out what generating the chosen pages will cost, counting each chunk with the AI service.
    public func estimate() async {
        phase = .estimating
        var estimates: [GenerationEstimate] = []
        let succeeded = await attempt {
            estimatedChunks = try await pdf.chunks(of: pages)
            exactShares = Dictionary(
                uniqueKeysWithValues: zip(estimatedChunks, GenerationAmount.share(exactCount, across: estimatedChunks)))
            for chunk in estimatedChunks {
                estimates.append(try await generator.estimate(await request(for: chunk)))
            }
        }
        phase = succeeded ? .estimated(estimates.reduce(.zero, +)) : .choosing
    }

    /// Generates the estimated pages, a chunk at a time. Ends at the first failure or when stopped: the chunks
    /// already done are kept, and the rest are noted in the draft so they can be tried again.
    public func generate() async {
        await generate(chunks: estimatedChunks)
    }

    /// Ends generation once the pages being read now are done, so the cards already paid for are kept.
    public func stop() {
        isStopping = true
    }

    /// Goes back to the choices, as they were, to change them and make cards again. Cards already made are kept.
    public func chooseAgain() {
        phase = .choosing
    }

    /// Why the latest run's left-out suggestions were not valid cards, each reason once: "1 suggestion was left out: it
    /// had no correct option." Nil when none were left out.
    public var leftOutText: String? {
        guard !leftOutInRun.isEmpty else { return nil }
        var reasons: [String] = []
        for reason in leftOutInRun where !reasons.contains(reason) { reasons.append(reason) }
        let count = leftOutInRun.count
        let verb = count == 1 ? "was" : "were"
        return "\(count.counted("suggestion")) \(verb) left out: \(reasons.joined(separator: "; "))."
    }

    /// Tries the pages that failed last time again.
    public func retryFailedPages() async {
        let failed = draft.failedPages
        draft.failedPages = []
        await generate(chunks: failed)
    }

    private func generate(chunks: [ClosedRange<Int>]) async {
        errorMessage = nil
        isStopping = false
        madeInRun = 0
        leftOutInRun = []
        for (index, chunk) in chunks.enumerated() {
            guard !isStopping else { return end(leaving: Array(chunks[index...])) }
            phase = .generating(pages: chunk, finished: index, total: chunks.count)
            do {
                let result = try await generator.generate(await request(for: chunk))
                draft.suggestions += result.cards.map(suggestion)
                draft.unusable += result.leftOut.count
                madeInRun += result.cards.count
                leftOutInRun += result.leftOut
                saveDraft()
            } catch {
                errorMessage = Self.message(for: error)
                return end(leaving: Array(chunks[index...]))
            }
        }
        phase = .finished
    }

    /// Notes the pages not done, so they can be tried again, and ends the generation.
    private func end(leaving pages: [ClosedRange<Int>]) {
        draft.failedPages += pages
        saveDraft()
        phase = .finished
    }

    private func request(for chunk: ClosedRange<Int>) async -> GenerationRequest {
        let isExact = amount == .exactly
        return GenerationRequest(
            document: await pdf.data(for: chunk), documentTitle: pdf.title, pages: chunk, kinds: kinds,
            cardsWanted: isExact ? exactShares[chunk, default: 1] : amount.cards(forPages: chunk.count),
            isExact: isExact, learningOutcomes: aimsAtOutcomes ? deck.outcomes.map(\.text) : [],
            guidance: guidance.trimmedOrNil)
    }

    /// The suggestion as a card of this deck, linked to the outcomes it was aimed at and to its pages.
    private func suggestion(from card: SuggestedCard) -> Suggestion {
        let outcomeIDs = aimsAtOutcomes ? card.outcomeIndices.map { deck.outcomes[$0].id } : []
        return Suggestion(
            card: Card(
                id: card.id, deckID: deck.id, content: card.content, explanation: card.explanation,
                outcomeIDs: outcomeIDs, source: CardSource(document: pdf.title, pages: card.pages),
                createdAt: clock.now))
    }

    private func saveDraft() {
        do {
            try drafts.save(draft)
        } catch {
            errorMessage = "The suggestions could not be saved, so they may be lost if the app quits."
        }
    }

    private func choicesChanged() {
        if case .estimated = phase { phase = .choosing }
    }
}
