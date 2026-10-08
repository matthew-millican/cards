import Domain
import Foundation
import Scheduling
import SwiftData
import Testing

@testable import Persistence

extension SwiftDataSuite {
    /// Each test builds the library a sync could leave behind, by adding records the way iCloud does: straight into
    /// the database, beside the ones already there.
    @Suite("Repair after sync")
    struct SyncRepairTests {
        private let now = Date(timeIntervalSince1970: 1_800_000_000)
        private let container: ModelContainer
        private let store: CardsStore
        private let deck: Deck
        private let card: Card

        init() throws {
            container = try PersistenceController.makeContainer(inMemory: true)
            store = CardsStore(modelContainer: container)
            deck = Deck(title: "Statistics", createdAt: now)
            card = Card(
                deckID: deck.id,
                content: .freeText(prompt: "Define the mean.", referenceAnswer: "Sum over count.", gradingNotes: nil),
                createdAt: now)
        }

        private func review(at days: Double, rating: Rating = .good) -> ReviewEvent {
            ReviewEvent(
                cardID: card.id, deckID: deck.id, reviewedAt: now.addingTimeInterval(days * 86_400), mode: .session,
                outcome: .correct, rating: rating, responseTime: 5, selectedOptionID: nil)
        }

        /// Adds records as if they had arrived from another device.
        private func arrive(_ records: (ModelContext) throws -> Void) throws {
            let context = ModelContext(container)
            try records(context)
            try context.save()
        }

        private func saveDeckAndCard() async throws {
            try await store.save(deck)
            try await store.save(card)
        }

        @Test("copies of the same deck, card and review are merged, keeping the most recently updated deck and card")
        func mergesCopies() async throws {
            try await saveDeckAndCard()
            let first = review(at: 0)
            try await store.record(first, state: FSRS().review(nil, rating: .good, at: first.reviewedAt))
            var edited = card
            edited.content = .freeText(prompt: "Define the mean.", referenceAnswer: "The average.", gradingNotes: nil)
            edited.updatedAt = now.addingTimeInterval(60)
            try arrive { context in
                let olderDeck = DeckRecord(id: deck.id)
                var older = deck
                older.title = "Stats"
                older.updatedAt = now.addingTimeInterval(-60)
                try olderDeck.update(from: older)
                let newerCard = CardRecord(id: card.id)
                try newerCard.update(from: edited)
                context.insert(olderDeck)
                context.insert(newerCard)
                context.insert(ReviewEventRecord(first))
            }

            let repair = try await SyncRepairer(modelContainer: container).repair()
            #expect(repair.duplicatesRemoved == 3)
            #expect(try await store.decks() == [deck])
            #expect(try await store.cards(deckID: deck.id) == [edited])
            #expect(try await store.events(deckID: deck.id) == [first])
        }

        @Test("two devices merging the same copies keep the same one, whichever order they hold them in")
        func devicesAgreeOnTheCopyKept() async throws {
            let copyIDs = [UUID(), UUID()]
            var kept: [UUID] = []
            for order in [copyIDs, copyIDs.reversed()] {
                let device = try PersistenceController.makeContainer(inMemory: true)
                let context = ModelContext(device)
                for copyID in order {
                    let record = DeckRecord(id: deck.id)
                    try record.update(from: deck)
                    record.copyID = copyID
                    context.insert(record)
                }
                try context.save()

                #expect(try await SyncRepairer(modelContainer: device).repair().duplicatesRemoved == 1)
                kept += try ModelContext(device).fetch(FetchDescriptor<DeckRecord>()).map(\.copyID)
            }
            #expect(kept.count == 2)
            #expect(Set(kept).count == 1)
        }

        @Test("copies that cannot be told apart are all kept, rather than risk two devices deleting different ones")
        func keepsCopiesThatCannotBeToldApart() async throws {
            let copyID = UUID()
            try arrive { context in
                for _ in 0..<2 {
                    let record = DeckRecord(id: deck.id)
                    try record.update(from: deck)
                    record.copyID = copyID
                    context.insert(record)
                }
            }
            #expect(try await SyncRepairer(modelContainer: container).repair() == SyncRepair())
        }

        @Test("reviews made on two devices while offline are combined into one schedule, as if made in order")
        func combinesOfflineReviews() async throws {
            try await saveDeckAndCard()
            let here = review(at: 0)
            let there = review(at: 3, rating: .again)
            let fsrs = FSRS()
            try await store.record(here, state: fsrs.review(nil, rating: .good, at: here.reviewedAt))
            try arrive { context in
                context.insert(ReviewEventRecord(there))
                let theirState = MemoryStateRecord(cardID: card.id)
                theirState.update(from: fsrs.review(nil, rating: .again, at: there.reviewedAt))
                theirState.reviewCount = 1
                context.insert(theirState)
            }

            let repair = try await SyncRepairer(modelContainer: container).repair()
            #expect(repair == SyncRepair(duplicatesRemoved: 1, schedulesRebuilt: 1))
            #expect(try await store.memoryStates() == [card.id: fsrs.replay([here, there], examDate: nil)])
        }

        @Test("a schedule that was started over leaves out the reviews before it, even when rebuilt")
        func rebuildKeepsReset() async throws {
            try await saveDeckAndCard()
            let fsrs = FSRS()
            let before = review(at: 0, rating: .again)
            try await store.record(before, state: fsrs.review(nil, rating: .again, at: before.reviewedAt))
            try await store.resetSchedule(cardID: card.id)
            let after = review(at: 1)
            try await store.record(after, state: fsrs.review(nil, rating: .good, at: after.reviewedAt))
            let elsewhere = review(at: 4)
            try arrive { context in context.insert(ReviewEventRecord(elsewhere)) }

            #expect(try await SyncRepairer(modelContainer: container).repair().schedulesRebuilt == 1)
            #expect(try await store.memoryStates() == [card.id: fsrs.replay([after, elsewhere], examDate: nil)])
        }

        @Test("a schedule saved before reviews were counted is trusted, not rebuilt")
        func trustsUncountedSchedules() async throws {
            try await saveDeckAndCard()
            let first = review(at: 0)
            let saved = MemoryState(stability: 9, difficulty: 3, lastReviewedAt: first.reviewedAt, dueAt: now)
            try arrive { context in
                context.insert(ReviewEventRecord(first))
                let state = MemoryStateRecord(cardID: card.id)
                state.update(from: saved)
                context.insert(state)
            }

            #expect(try await SyncRepairer(modelContainer: container).repair() == SyncRepair())
            #expect(try await store.memoryStates() == [card.id: saved])
            #expect(
                try await SyncRepairer(modelContainer: container).repair() == SyncRepair(),
                "its count is filled in, so it stays trusted")
        }

        @Test("a library with nothing to put right is left as it is")
        func nothingToRepair() async throws {
            try await saveDeckAndCard()
            let first = review(at: 0)
            let state = FSRS().review(nil, rating: .good, at: first.reviewedAt)
            try await store.record(first, state: state)

            #expect(try await SyncRepairer(modelContainer: container).repair() == SyncRepair())
            #expect(try await store.memoryStates() == [card.id: state])
        }
    }
}
