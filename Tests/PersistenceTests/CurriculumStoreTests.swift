import Domain
import Foundation
import SwiftData
import Testing

@testable import Persistence

extension SwiftDataSuite {
    @Suite("Curriculum checks")
    struct CurriculumStoreTests {
        private let now = Date(timeIntervalSince1970: 1_800_000_000)

        private func check(at seconds: TimeInterval, guideID: UUID) -> CurriculumCheck {
            CurriculumCheck(
                checkedAt: now.addingTimeInterval(seconds), guideID: guideID, guideName: "Exam guide",
                deckIDs: [UUID()], summary: "Mostly covered.",
                topics: [.init(title: "Means", section: "Basics", coverage: .partial, cardIDs: [UUID()], note: "Yes.")])
        }

        @Test("checks are kept newest first, and checks of the same guide share it")
        func keepsChecks() async throws {
            let store = try SwiftDataSuite.makeStore()
            let guideID = UUID()
            let pdf = Data("%PDF-1.4 guide".utf8)
            let first = check(at: 0, guideID: guideID)
            let second = check(at: 60, guideID: guideID)
            try await store.save(first, guide: .pdf(pdf))
            try await store.save(second, guide: nil)

            #expect(try await store.curriculumChecks() == [second, first])
            #expect(try await store.curriculumGuide(id: guideID) == .pdf(pdf))
        }

        @Test("deleting a check keeps a guide another check shares, and the last one takes the guide with it")
        func deletes() async throws {
            let store = try SwiftDataSuite.makeStore()
            let guideID = UUID()
            let first = check(at: 0, guideID: guideID)
            let second = check(at: 60, guideID: guideID)
            try await store.save(first, guide: .text("1. Means"))
            try await store.save(second, guide: nil)

            try await store.deleteCurriculumCheck(id: first.id)
            #expect(try await store.curriculumChecks() == [second])
            #expect(try await store.curriculumGuide(id: guideID) == .text("1. Means"))
            try await store.deleteCurriculumCheck(id: second.id)
            #expect(try await store.curriculumChecks().isEmpty)
            #expect(try await store.curriculumGuide(id: guideID) == nil)
            await #expect(throws: AppError.notFound) { try await store.deleteCurriculumCheck(id: second.id) }
        }

        @Test("copies of a check and its guide that arrive from two devices are merged into one")
        func mergesCopies() async throws {
            let container = try PersistenceController.makeContainer(inMemory: true)
            let store = CardsStore(modelContainer: container)
            let saved = check(at: 0, guideID: UUID())
            try await store.save(saved, guide: .text("1. Means"))
            let context = ModelContext(container)
            let copy = CurriculumCheckRecord(id: saved.id)
            try copy.update(from: saved)
            context.insert(copy)
            context.insert(CurriculumGuideRecord(id: saved.guideID, guide: .text("1. Means")))
            try context.save()

            #expect(try await SyncRepairer(modelContainer: container).repair().duplicatesRemoved == 2)
            #expect(try await store.curriculumChecks() == [saved])
            #expect(try await store.curriculumGuide(id: saved.guideID) == .text("1. Means"))
        }
    }
}
