import Domain
import Foundation
import Testing

@Suite("Free-text grading rules")
struct GradingRuleTests {
    @Test("a score maps to the rating bands: again, hard, good, easy")
    func scoreBands() {
        #expect(Rating(score: 0) == .again)
        #expect(Rating(score: 0.39) == .again)
        #expect(Rating(score: 0.4) == .hard)
        #expect(Rating(score: 0.64) == .hard)
        #expect(Rating(score: 0.65) == .good)
        #expect(Rating(score: 0.9) == .good)
        #expect(Rating(score: 0.91) == .easy)
        #expect(Rating(score: 1) == .easy)
    }

    @Test("every grading problem has a readable message, reachable through AppError")
    func problemMessages() {
        let problems: [GradingProblem] = [
            .noAPIKey, .invalidAPIKey, .rateLimited, .serviceUnavailable, .offline, .timedOut,
            .spendLimitReached, .requestRejected, .requestTooLarge, .unusableResponse,
        ]
        for problem in problems {
            #expect(!problem.message.isEmpty)
            #expect(AppError.grading(problem).userMessage == problem.message)
        }
    }

    @Test("a review with a graded written answer round-trips through Codable")
    func codable() throws {
        let grade = Grade(
            score: 0.7, feedback: "Close.", matchedPoints: ["a"], missingPoints: ["b"], model: "m", promptVersion: 1)
        let event = ReviewEvent(
            cardID: UUID(), deckID: UUID(), reviewedAt: Date(timeIntervalSince1970: 1_800_000_000), mode: .session,
            outcome: .correct, rating: .good, responseTime: 30, selectedOptionID: nil,
            freeText: FreeTextAnswer(text: "my answer", grade: grade, overridden: true))
        let data = try JSONEncoder().encode(event)
        #expect(try JSONDecoder().decode(ReviewEvent.self, from: data) == event)
    }

    @Test("a review saved before free-text cards existed still decodes")
    func oldEventsDecode() throws {
        let event = ReviewEvent(
            cardID: UUID(), deckID: UUID(), reviewedAt: Date(timeIntervalSince1970: 1_800_000_000), mode: .session,
            outcome: .correct, rating: .good, responseTime: 3, selectedOptionID: UUID())
        let encoded = try JSONEncoder().encode(event)
        var json = try #require(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        json["freeText"] = nil
        let old = try JSONSerialization.data(withJSONObject: json)
        #expect(try JSONDecoder().decode(ReviewEvent.self, from: old) == event)
    }
}
