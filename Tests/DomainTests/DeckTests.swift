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

    @Test("cleaned() trims, normalises tags, drops blank outcomes and keeps outcome ids")
    func cleaned() {
        let kept = LearningOutcome(text: "  Prove it ")
        var dirty = deck(title: "  Topology ", tags: ["A", "a"])
        dirty.outcomes = [kept, LearningOutcome(text: "   ")]
        let clean = dirty.cleaned()
        #expect(clean.title == "Topology")
        #expect(clean.tags == ["a"])
        #expect(clean.outcomes == [LearningOutcome(id: kept.id, text: "Prove it")])
    }

    @Test("deleted deck reports purge date 30 days after deletion")
    func purgeDate() {
        var deleted = deck()
        #expect(!deleted.isDeleted)
        #expect(deleted.purgeDate == nil)
        deleted.deletedAt = now
        #expect(deleted.isDeleted)
        #expect(deleted.purgeDate == now.addingTimeInterval(30 * 86_400))
    }
}
