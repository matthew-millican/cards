import Domain
import Foundation
import Testing

@testable import Features

@MainActor
@Suite("Ambient mode: putting cards off and leaving them out")
struct AmbientPutOffTests {
    private let harness = Harness()

    @Test("Later hides the card and sends it to the back, so the other cards have a turn first")
    func later() async throws {
        let (deck, _) = try await harness.deckWithAmbientCard(prompt: "First")
        var second = harness.mcCard(deckID: deck.id, prompt: "Second")
        second.createdAt = harness.clock.now.addingTimeInterval(1)
        try await harness.store.save(second)
        let model = harness.ambient()

        await model.showNextCard()
        #expect(model.shownQuestion?.prompt == "First")
        model.later()
        #expect(model.phase == .idle)
        await model.showNextCard()
        #expect(model.shownQuestion?.prompt == "Second")
    }

    @Test("Later never hides a card for good; put off three times, it suggests leaving it out of ambient mode")
    func suggestsAfterThreePutOffs() async throws {
        let (_, card) = try await harness.deckWithAmbientCard(prompt: "Long one")
        let model = harness.ambient()

        for _ in 1...3 {
            await model.showNextCard()
            #expect(model.shownQuestion?.card.id == card.id)
            #expect(!model.suggestsLeavingOut)
            model.later()
        }
        await model.showNextCard()
        #expect(model.shownQuestion?.card.id == card.id, "still asked after three Laters")
        #expect(model.suggestsLeavingOut)

        try await model.choose(#require(model.shownQuestion?.correctOption))
        #expect(!harness.ambientSettings.suggestsLeavingOut(card.id), "answering starts the count again")
    }

    @Test("a card left out of ambient mode is saved so, hidden, never asked again, and is not a review")
    func leaveOut() async throws {
        let (deck, card) = try await harness.deckWithAmbientCard(prompt: "Involved")
        let model = harness.ambient()

        await model.showNextCard()
        await model.leaveOutOfAmbient()
        #expect(model.phase == .idle)
        #expect(try await harness.store.card(id: card.id)?.showsInAmbient == false)
        #expect(try await harness.store.events(deckID: deck.id).isEmpty)

        await model.showNextCard()
        #expect(model.phase == .idle, "with only a left-out card in scope, nothing is shown")
    }

    @Test("a card left out of ambient mode is not planned as a notification")
    func leftOutNotPlanned() async throws {
        let (deck, _) = try await harness.deckWithAmbientCard(prompt: "Asked")
        var involved = harness.mcCard(deckID: deck.id, prompt: "Involved")
        involved.showsInAmbient = false
        try await harness.store.save(involved)
        let notifier = FakeNotifier()

        await harness.ambient(notifier: notifier).planNotifications(isOn: true)
        let planned = await notifier.scheduled
        #expect(!planned.isEmpty)
        #expect(planned.allSatisfy { $0.cardID != involved.id })
    }

    @Test("answering a card in a study session starts its put-off count again")
    func sessionClearsPutOffs() async throws {
        let (_, card) = try await harness.deckWithAmbientCard()
        for _ in 1...AmbientSettings.putOffsBeforeSuggesting { harness.ambientSettings.recordPutOff(card.id) }
        #expect(harness.ambientSettings.suggestsLeavingOut(card.id))

        let session = StudySessionViewModel(environment: harness.environment())
        await session.start()
        guard case .asking(let question) = session.phase else {
            Issue.record("no card in the session")
            return
        }
        try await session.choose(#require(question.correctOption))
        #expect(!harness.ambientSettings.suggestsLeavingOut(card.id))
    }
}
