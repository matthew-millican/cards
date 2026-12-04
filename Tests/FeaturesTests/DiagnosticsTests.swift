import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("Diagnostics")
struct DiagnosticsTests {
    private let harness = Harness()

    @Test("the report counts decks, cards and reviews, and shows no card text or key")
    func report() async throws {
        let deck = harness.deck("Secret deck title")
        var suspended = harness.mcCard(deckID: deck.id, prompt: "Secret prompt")
        suspended.suspended = true
        let live = harness.mcCard(deckID: deck.id, prompt: "Another secret")
        try await harness.store.save(deck)
        try await harness.store.save(suspended)
        try await harness.store.save(live)
        try await harness.store.save(harness.deck("Done", status: .completed))
        try await harness.recordReview(live, .correct, daysAgo: 2)
        try await harness.recordReview(live, .incorrect, daysAgo: 1)
        try harness.keys.save("sk-secret-key")

        let model = DiagnosticsViewModel(environment: harness.environment())
        await model.load()

        let report = try #require(model.report)
        #expect(report.activeDecks == 1)
        #expect(report.completedDecks == 1)
        #expect(report.cards == 2)
        #expect(report.suspendedCards == 1)
        #expect(report.sessionReviews == 2)
        #expect(report.ambientReviews == 0)
        #expect(report.scheduledCards == 1)
        #expect(report.hasAPIKey)
        #expect(report.backupsKept == nil)

        for secret in ["Secret deck title", "Secret prompt", "Another secret", "sk-secret-key"] {
            #expect(!report.text.contains(secret))
        }
        #expect(report.text.contains("Decks: 1 active, 1 completed"))
        #expect(report.text.contains("key saved"))
    }

    @Test("an empty library reports zeros")
    func empty() async throws {
        let model = DiagnosticsViewModel(environment: harness.environment())
        await model.load()
        let report = try #require(model.report)
        #expect(report.cards == 0 && report.sessionReviews == 0 && !report.hasAPIKey)
        #expect(report.text.contains("no key"))
    }

    @Test("a failure to read the library shows a message")
    func failure() async {
        let environment = AppEnvironment(
            decks: FailingDeckRepository(), cards: harness.store, reviews: harness.store, grader: harness.grader,
            improver: harness.improver, generator: harness.generator, curriculumChecker: harness.curriculumChecker,
            apiKeys: harness.keys, preferences: harness.preferences, drafts: harness.drafts,
            curriculumChecks: harness.curriculumChecks)
        let model = DiagnosticsViewModel(environment: environment)
        await model.load()
        #expect(model.report == nil)
        #expect(model.errorMessage != nil)
    }
}
