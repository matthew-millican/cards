import Domain
import Testing

@Suite("ReviewOutcome rating")
struct ReviewOutcomeTests {
    @Test("a wrong answer and 'I don't know' are both rated again, however fast")
    func failuresAreAgain() {
        for time in [0.5, 10, 60] {
            #expect(ReviewOutcome.incorrect.rating(responseTime: time) == .again)
            #expect(ReviewOutcome.dontKnow.rating(responseTime: time) == .again)
        }
    }

    @Test("a correct answer is easy when fast, good in between, hard when slow")
    func correctAnswerSpeed() {
        #expect(ReviewOutcome.correct.rating(responseTime: ReviewOutcome.fastAnswer) == .easy)
        #expect(ReviewOutcome.correct.rating(responseTime: 10) == .good)
        #expect(ReviewOutcome.correct.rating(responseTime: ReviewOutcome.slowAnswer) == .hard)
    }

    @Test("an ambient answer is lighter evidence: never easy, but wrong and slow count as before")
    func ambientNeverEasy() {
        #expect(ReviewOutcome.correct.rating(responseTime: 1, mode: .ambient) == .good)
        #expect(ReviewOutcome.correct.rating(responseTime: ReviewOutcome.slowAnswer, mode: .ambient) == .hard)
        #expect(ReviewOutcome.incorrect.rating(responseTime: 1, mode: .ambient) == .again)
    }
}
