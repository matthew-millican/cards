import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("Cards from a PDF: how many, and going again")
struct CardGenerationRunTests {
    private let harness = Harness()

    /// A model for a PDF of `pages` pages and a deck with one outcome.
    private func model(pages: Int = 45) async throws -> CardGenerationViewModel {
        let deck = harness.deck("Statistics", outcomes: ["Find a mean"])
        try await harness.store.save(deck)
        let pdf = try PDFImport(data: TestPDF.make(pages: pages), title: "Lecture 3")
        return try CardGenerationViewModel(pdf: pdf, deck: deck, environment: harness.environment())
    }

    @Test("cards shared out across parts follow their pages, each asks for at least one, and they add up")
    func shares() {
        #expect(GenerationAmount.share(6, across: [1...20, 21...40, 41...45]) == [3, 2, 1])
        #expect(GenerationAmount.share(50, across: [1...20, 21...40, 41...45]).reduce(0, +) == 50)
        #expect(GenerationAmount.share(1, across: [1...20, 21...25]) == [1, 1], "every part asks for one")
        #expect(GenerationAmount.share(6, across: [1...1]) == [6])
    }

    @Test("with \"Exactly\", each part asks for its share of the number, marked exact, and the number stays 1 to 50")
    func exactly() async throws {
        let model = try await model()
        model.amount = .exactly
        #expect(model.exactCount == 45, "starts at what Standard would give")
        model.exactCount = 6
        #expect(model.cardsWanted == 6)
        await model.estimate()
        await model.generate()

        let requests = await harness.generator.requests
        #expect(requests.map(\.cardsWanted) == [3, 2, 1])
        #expect(requests.allSatisfy { $0.isExact })

        model.exactCount = 80
        #expect(model.exactCount == 50)
        model.exactCount = 0
        #expect(model.exactCount == 1)
    }

    @Test("a run that makes no cards says so, giving each reason for those left out once")
    func noCards() async throws {
        let model = try await model(pages: 5)
        let reasons = ["it had no correct option", "it had no question", "it had no correct option"]
        await harness.generator.respond(with: GenerationResult(cards: [], leftOut: reasons))
        await model.estimate()
        await model.generate()

        #expect(model.madeInRun == 0)
        #expect(model.leftOutText == "3 suggestions were left out: it had no correct option; it had no question.")
    }

    @Test("a run where the AI returns nothing at all has no reasons to give")
    func nothingBack() async throws {
        let model = try await model(pages: 5)
        await harness.generator.respond(with: GenerationResult(cards: []))
        await model.estimate()
        await model.generate()
        #expect(model.madeInRun == 0)
        #expect(model.leftOutText == nil)
    }

    @Test("trying again keeps the choices, and a second run adds to the cards already made")
    func chooseAgain() async throws {
        let model = try await model(pages: 5)
        model.guidance = "Back-off"
        model.amount = .thorough
        await model.estimate()
        await model.generate()
        #expect(model.madeInRun == 1)

        model.chooseAgain()
        #expect(model.phase == .choosing)
        #expect(model.guidance == "Back-off" && model.amount == .thorough && model.pages == 1...5)
        await model.estimate()
        await model.generate()
        #expect(model.draft.suggestions.count == 2)
        #expect(model.madeInRun == 1, "counts the latest run only")
    }
}
