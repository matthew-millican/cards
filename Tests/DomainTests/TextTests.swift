import Testing

@testable import Domain

@Suite("Text")
struct TextTests {
    @Test("a count takes the singular only for one")
    func counted() {
        #expect(0.counted("card") == "0 cards")
        #expect(1.counted("card") == "1 card")
        #expect(2.counted("card") == "2 cards")
    }
}
