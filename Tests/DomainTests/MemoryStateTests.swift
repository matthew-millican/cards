import Domain
import Foundation
import Testing

@Suite("MemoryState")
struct MemoryStateTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func state(stability: Double = 5, difficulty: Double = 5) -> MemoryState {
        MemoryState(stability: stability, difficulty: difficulty, lastReviewedAt: now, dueAt: now)
    }

    @Test("a state a real review could produce is valid")
    func valid() {
        #expect(state().isValid)
        #expect(state(stability: 0.001, difficulty: 1).isValid)
        #expect(state(stability: 36_500, difficulty: 10).isValid)
    }

    @Test("zero, negative, infinite and NaN values are invalid")
    func invalid() {
        for stability in [0, -1, .infinity, .nan] as [Double] { #expect(!state(stability: stability).isValid) }
        for difficulty in [0, 0.5, 10.5, .infinity, .nan] as [Double] {
            #expect(!state(difficulty: difficulty).isValid)
        }
    }
}
