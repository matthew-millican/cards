import Foundation
import Testing

@testable import Domain

@Suite("Deck")
struct DeckTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func deck(title: String = "Linear Algebra", tags: [String] = [], outcomes: [String] = []) -> Deck {
        Deck(title: title, tags: tags, outcomes: outcomes.map { LearningOutcome(text: $0) }, createdAt: now)
    }

    @Test("valid deck has no issues")
    func valid() {
        #expect(deck(tags: ["maths"], outcomes: ["Define a basis"]).validationIssues().isEmpty)
    }

    @Test("blank title is rejected")
    func blankTitle() {
        #expect(deck(title: "   ").validationIssues() == [.deckTitleEmpty])
    }

    @Test("over-long title is rejected")
    func longTitle() {
        let issues = deck(title: String(repeating: "a", count: 121)).validationIssues()
        #expect(issues == [.deckTitleTooLong(max: 120)])
    }

    @Test("blank outcome is rejected")
    func blankOutcome() {
        #expect(deck(outcomes: ["ok", " "]).validationIssues() == [.outcomeEmpty])
    }

    @Test("too many outcomes is rejected")
    func tooManyOutcomes() {
        let issues = deck(outcomes: Array(repeating: "x", count: 51)).validationIssues()
        #expect(issues == [.tooManyOutcomes(max: 50)])
    }

    @Test("tags are normalised: trimmed, lowercased, collapsed, de-duplicated, order kept")
    func tagNormalisation() {
        let result = Deck.normalizedTags([" Stats ", "stats", "Machine   Learning", "", "ML", "ml"])
        #expect(result == ["stats", "machine learning", "ml"])
    }

    @Test("too many distinct tags is rejected; duplicates do not count")
    func tagLimits() {
        let many = (0..<21).map { "tag\($0)" }
        #expect(deck(tags: many).validationIssues() == [.tooManyTags(max: 20)])
        #expect(deck(tags: Array(repeating: "same", count: 30)).validationIssues().isEmpty)
    }

    @Test("over-long tag is rejected")
    func longTag() {
        #expect(deck(tags: [String(repeating: "t", count: 41)]).validationIssues() == [.tagTooLong(max: 40)])
    }

    @Test("validatedForSave trims, normalises tags and keeps outcome ids")
    func validatedForSave() throws {
        let outcome = LearningOutcome(text: "  Prove it ")
        var dirty = deck(title: "  Topology ", tags: ["A", "a"])
        dirty.outcomes = [outcome]
        let clean = try dirty.validatedForSave()
        #expect(clean.title == "Topology")
        #expect(clean.tags == ["a"])
        #expect(clean.outcomes == [LearningOutcome(id: outcome.id, text: "Prove it")])
    }

    @Test("validatedForSave throws the first validation problem")
    func validatedForSaveRejects() {
        #expect(throws: AppError.validation(ValidationIssue.deckTitleEmpty.message)) {
            try deck(title: " ").validatedForSave()
        }
    }

    @Test("a deleted deck expires exactly 30 days after deletion; a live deck never does")
    func expiry() {
        var deleted = deck()
        #expect(!deleted.isDeleted)
        #expect(!deleted.isExpired(now: now.addingTimeInterval(365 * 86_400)))
        deleted.deletedAt = now
        #expect(deleted.isDeleted)
        #expect(!deleted.isExpired(now: now.addingTimeInterval(30 * 86_400 - 1)))
        #expect(deleted.isExpired(now: now.addingTimeInterval(30 * 86_400)))
    }
}

@Suite("Deck status transitions")
struct DeckStatusTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let later = Date(timeIntervalSince1970: 1_800_100_000)

    @Test("completing records the time; reopening clears it")
    func completeAndReopen() {
        let deck = Deck(title: "D", createdAt: now)
        let done = deck.withStatus(.completed, at: later)
        #expect(done.status == .completed)
        #expect(done.completedAt == later)
        #expect(done.updatedAt == later)
        let reopened = done.withStatus(.active, at: later.addingTimeInterval(5))
        #expect(reopened.status == .active)
        #expect(reopened.completedAt == nil)
    }

    @Test("archiving keeps an existing completion date")
    func archiveKeepsCompletion() {
        let done = Deck(title: "D", createdAt: now).withStatus(.completed, at: later)
        #expect(done.withStatus(.archived, at: later.addingTimeInterval(5)).completedAt == later)
    }

    @Test("days until purge rounds up, never goes negative, and is nil for live decks")
    func daysUntilPurge() {
        var deck = Deck(title: "D", createdAt: now)
        #expect(deck.daysUntilPurge(now: now) == nil)
        deck.deletedAt = now
        #expect(deck.daysUntilPurge(now: now) == 30)
        #expect(deck.daysUntilPurge(now: now.addingTimeInterval(29.5 * 86_400)) == 1)
        #expect(deck.daysUntilPurge(now: now.addingTimeInterval(40 * 86_400)) == 0)
    }
}

@Suite("Deck exam countdown")
struct DeckExamTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }

    private func date(_ day: Int, hour: Int = 12) -> Date {
        let components = DateComponents(year: 2027, month: 3, day: day, hour: hour)
        return calendar.date(from: components) ?? .distantPast
    }

    @Test("counts calendar days, ignoring time of day")
    func counts() {
        var deck = Deck(title: "D", createdAt: date(1))
        #expect(deck.daysUntilExam(now: date(1), calendar: calendar) == nil)
        deck.examDate = date(11, hour: 9)
        #expect(deck.daysUntilExam(now: date(1, hour: 23), calendar: calendar) == 10)
        #expect(deck.daysUntilExam(now: date(11, hour: 20), calendar: calendar) == 0)
        #expect(deck.daysUntilExam(now: date(13), calendar: calendar) == -2)
    }
}
