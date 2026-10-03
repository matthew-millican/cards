import Domain
import Foundation
import Testing

@testable import Scheduling

@Suite("CardHealth")
struct CardHealthTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let options = [ChoiceOption(text: "A"), ChoiceOption(text: "B"), ChoiceOption(text: "C")]

    private func card(suspended: Bool = false) -> Card {
        Card(
            deckID: UUID(),
            content: .multipleChoice(prompt: "Q", options: options, correctOptionID: options[0].id),
            suspended: suspended, createdAt: now)
    }

    private func writtenCard() -> Card {
        Card(
            deckID: UUID(), content: .freeText(prompt: "Q", referenceAnswer: "R", gradingNotes: nil), createdAt: now)
    }

    private enum Answer {
        case right
        case wrong(ChoiceOption)
        case dontKnow
    }

    /// One review per answer, a day apart, oldest first.
    private func reviews(_ card: Card, _ answers: [Answer]) -> [ReviewEvent] {
        answers.enumerated().map { index, answer in
            let outcome: ReviewOutcome
            var chosen: UUID?
            switch answer {
            case .right: outcome = .correct
            case .wrong(let option): (outcome, chosen) = (.incorrect, option.id)
            case .dontKnow: outcome = .dontKnow
            }
            return ReviewEvent(
                cardID: card.id, deckID: card.deckID, reviewedAt: now.addingTimeInterval(Double(index) * 86_400),
                mode: .session, outcome: outcome, rating: outcome.rating(responseTime: 8), responseTime: 8,
                selectedOptionID: chosen)
        }
    }

    private func flagged(_ card: Card, _ answers: [Answer]) -> CardHealth? {
        CardHealth.flagged(cards: [card], events: reviews(card, answers)).first
    }

    @Test("a card answered well is not flagged")
    func healthy() {
        #expect(flagged(card(), [.right, .right, .wrong(options[1]), .right, .right, .right]) == nil)
    }

    @Test("a card that keeps slipping after being answered well is a leech")
    func leech() throws {
        let health = try #require(
            flagged(
                card(), [.right, .wrong(options[1]), .right, .dontKnow, .right, .wrong(options[2]), .right, .dontKnow]))
        #expect(health.lapses == 4)
        #expect(health.concerns.contains(.leech))
    }

    @Test("several wrong answers in a row count as one lapse")
    func consecutiveFailures() throws {
        let health = try #require(
            flagged(
                card(),
                [
                    .right, .wrong(options[1]), .wrong(options[2]), .wrong(options[1]), .wrong(options[2]),
                    .wrong(options[1]),
                ]))
        #expect(health.lapses == 1)
        #expect(!health.concerns.contains(.leech))
        #expect(health.concerns.contains(.poorAccuracy))
    }

    @Test("poor accuracy needs enough reviews, and only recent reviews count")
    func accuracy() throws {
        #expect(flagged(card(), [.wrong(options[1]), .wrong(options[2]), .dontKnow, .wrong(options[1])]) == nil)
        let five = try #require(
            flagged(card(), [.right, .wrong(options[1]), .wrong(options[2]), .dontKnow, .wrong(options[1])]))
        #expect(five.concerns == [.poorAccuracy])
        #expect(five.accuracy == 0.2)

        let recovered: [Answer] = Array(repeating: .wrong(options[1]), count: 6) + Array(repeating: .right, count: 10)
        #expect(flagged(card(), recovered) == nil)
    }

    @Test("one wrong option chosen again and again is flagged as a trap")
    func trapOption() throws {
        let health = try #require(
            flagged(card(), [.right, .right, .wrong(options[1]), .wrong(options[1]), .wrong(options[1]), .right]))
        #expect(health.concerns == [.trapOption])
        #expect(health.advice == .checkOption)
        #expect(health.commonWrongOption == options[1])
    }

    @Test("wrong answers spread over the options are not a trap")
    func spreadOptions() {
        #expect(
            flagged(card(), [.right, .right, .wrong(options[1]), .wrong(options[2]), .wrong(options[1]), .right]) == nil
        )
    }

    @Test("advice depends on whether the answers were mostly wrong or mostly 'I don't know'")
    func advice() throws {
        let wrong = try #require(
            flagged(
                card(), [.wrong(options[1]), .wrong(options[2]), .wrong(options[1]), .wrong(options[2]), .dontKnow]))
        #expect(wrong.advice == .rewrite)
        #expect(wrong.dontKnowShare == 0.2)

        let unknown = try #require(flagged(card(), [.dontKnow, .dontKnow, .dontKnow, .wrong(options[1]), .dontKnow]))
        #expect(unknown.advice == .explainOrSplit)
        #expect(unknown.dontKnowShare == 0.8)
        #expect(unknown.averageSeconds == 8)
    }

    @Test("a point the grader keeps noting as missed is a repeated mistake")
    func repeatedMistake() throws {
        let card = writtenCard()
        let events = (0..<3).map { index in
            let grade = Grade(
                score: 0.2, feedback: "", matchedPoints: [], missingPoints: ["Units"], model: "m", promptVersion: 1)
            return ReviewEvent(
                cardID: card.id, deckID: card.deckID, reviewedAt: now.addingTimeInterval(Double(index) * 86_400),
                mode: .session, outcome: .incorrect, rating: .again, responseTime: 30, selectedOptionID: nil,
                freeText: FreeTextAnswer(text: "x", grade: grade))
        }
        let health = try #require(CardHealth.flagged(cards: [card], events: events).first)
        #expect(health.concerns == [.repeatedMistake])
        #expect(health.commonMissedPoint == "Units")
    }

    @Test("suspended and never-reviewed cards are left out, and the worst card comes first")
    func selection() throws {
        let bad = card()
        let worse = card()
        let suspended = card(suspended: true)
        let unreviewed = card()
        let failing: [Answer] = [.right, .wrong(options[1]), .wrong(options[2]), .dontKnow, .wrong(options[1])]
        let events =
            reviews(bad, failing)
            + reviews(worse, [.wrong(options[1]), .wrong(options[2]), .dontKnow, .dontKnow, .wrong(options[1])])
            + reviews(suspended, failing)
        let result = CardHealth.flagged(cards: [bad, worse, suspended, unreviewed], events: events)
        #expect(result.map(\.card.id) == [worse.id, bad.id])
    }
}
