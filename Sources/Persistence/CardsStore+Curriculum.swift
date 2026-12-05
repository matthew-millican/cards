public import Domain
public import Foundation
import SwiftData

extension CardsStore: CurriculumCheckRepository {
    public func curriculumChecks() async throws -> [CurriculumCheck] {
        try run {
            let records = try modelContext.fetch(
                FetchDescriptor<CurriculumCheckRecord>(sortBy: [SortDescriptor(\.checkedAt, order: .reverse)]))
            return try records.map { try $0.check() }
        }
    }

    public func curriculumGuide(id: UUID) async throws -> CurriculumGuide? {
        try run { try guideRecord(id: id)?.guide }
    }

    public func save(_ check: CurriculumCheck, guide: CurriculumGuide?) async throws {
        try run {
            if let guide, try guideRecord(id: check.guideID) == nil {
                modelContext.insert(CurriculumGuideRecord(id: check.guideID, guide: guide))
            }
            let record = try checkRecord(id: check.id) ?? insert(CurriculumCheckRecord(id: check.id))
            try record.update(from: check)
            try modelContext.save()
        }
    }

    public func deleteCurriculumCheck(id: UUID) async throws {
        try run {
            guard let record = try checkRecord(id: id) else { throw AppError.notFound }
            let guideID = record.guideID
            modelContext.delete(record)
            let sharing = try modelContext.fetchCount(
                FetchDescriptor(predicate: #Predicate<CurriculumCheckRecord> { $0.guideID == guideID && $0.id != id }))
            if sharing == 0, let guide = try guideRecord(id: guideID) { modelContext.delete(guide) }
            try modelContext.save()
        }
    }

    private func checkRecord(id: UUID) throws -> CurriculumCheckRecord? {
        try modelContext.fetch(FetchDescriptor(predicate: #Predicate<CurriculumCheckRecord> { $0.id == id })).first
    }

    private func guideRecord(id: UUID) throws -> CurriculumGuideRecord? {
        try modelContext.fetch(FetchDescriptor(predicate: #Predicate<CurriculumGuideRecord> { $0.id == id })).first
    }
}
