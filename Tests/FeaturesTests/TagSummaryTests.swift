import Testing

@testable import Features

@Suite("Tag summary")
struct TagSummaryTests {
    @Test("nothing is said when every tag is shown, and the count of hidden tags otherwise")
    func more() {
        #expect(TagSummary.moreLabel(for: ["maths", "exam", "demo"], showing: 3) == nil)
        #expect(TagSummary.moreLabel(for: ["maths", "exam", "demo"], showing: 1) == "+ 2 more")
        #expect(TagSummary.moreLabel(for: ["maths", "exam", "demo"], showing: 0) == "+ 3 more")
        #expect(TagSummary.moreLabel(for: [], showing: 0) == nil)
    }
}
