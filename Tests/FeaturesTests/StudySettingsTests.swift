import Domain
import Foundation
import Scheduling
import Testing

@testable import Features

@MainActor
@Suite("Study settings")
struct StudySettingsTests {
    private let harness = Harness()

    @Test("everything starts at the defaults")
    func defaults() {
        let settings = StudySettings(defaults: Harness.freshDefaults())
        #expect(settings.sessionSize == StudySettings.defaultSessionSize)
        #expect(settings.newCardLimit == StudySettings.defaultNewCardLimit)
        #expect(settings.learnt == LearntThresholds())
        #expect(settings.cardHealth == CardHealthThresholds())
    }

    @Test("choices are remembered, and unreadable saved rules fall back to the defaults")
    func remembered() {
        let defaults = Harness.freshDefaults()
        let settings = StudySettings(defaults: defaults)
        settings.sessionSize = 40
        settings.learnt.cardsPerOutcome = 5
        settings.cardHealth.leechLapses = 6

        let reloaded = StudySettings(defaults: defaults)
        #expect(reloaded.sessionSize == 40)
        #expect(reloaded.learnt.cardsPerOutcome == 5)
        #expect(reloaded.cardHealth.leechLapses == 6)

        defaults.set(Data("nonsense".utf8), forKey: "study.learnt")
        #expect(StudySettings(defaults: defaults).learnt == LearntThresholds())
    }

    @Test("the settings screen changes the stored rules, and reset puts them back")
    func settingsScreen() async {
        let model = SettingsViewModel(environment: harness.environment())
        model.sessionSize = 30
        model.learnt.retrievability = 0.8
        model.cardHealth.leechLapses = 7
        #expect(harness.studySettings.sessionSize == 30)
        #expect(harness.studySettings.learnt.retrievability == 0.8)
        #expect(harness.studySettings.cardHealth.leechLapses == 7)

        model.resetRules()
        #expect(harness.studySettings.learnt == LearntThresholds())
        #expect(harness.studySettings.cardHealth == CardHealthThresholds())
        #expect(harness.studySettings.sessionSize == 30)
    }

    @Test("a study session starts with the saved size, and remembers a change")
    func sessionSize() {
        harness.studySettings.sessionSize = 15
        let session = StudySessionViewModel(environment: harness.environment())
        #expect(session.sessionSize == 15)
        session.newCardLimit = 25
        #expect(harness.studySettings.newCardLimit == 25)
    }

    @Test("a card is flagged sooner when the rules are loosened")
    func rulesChangeWhatIsFlagged() async throws {
        let deck = harness.deck("Hard")
        var card = harness.mcCard(deckID: deck.id)
        card.createdAt = harness.clock.now.addingTimeInterval(-30 * 86_400)
        card.updatedAt = card.createdAt
        try await harness.store.save(deck)
        try await harness.store.save(card)
        for daysAgo in [4.0, 3, 2, 1] { try await harness.recordReview(card, .incorrect, daysAgo: daysAgo) }

        func flaggedCount(_ settings: StudySettings) async -> Int {
            let detail = DeckDetailViewModel(
                deckID: deck.id, decks: harness.store, cards: harness.store, reviews: harness.store,
                changes: harness.changes, clock: harness.clock,
                dismissals: Dismissals(defaults: Harness.freshDefaults()),
                settings: settings)
            await detail.load()
            return detail.needsAttention.count
        }

        #expect(await flaggedCount(harness.studySettings) == 0)
        harness.studySettings.cardHealth.reviewsForAccuracy = 3
        #expect(await flaggedCount(harness.studySettings) == 1)
    }
}
