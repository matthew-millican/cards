import Testing

@testable import Features

@Suite("Tag summary")
struct TagSummaryTests {
    @Test("every tag is listed when they all fit, and the summary says how many are hidden otherwise")
    func line() {
        #expect(TagSummary.text(for: ["maths", "exam", "demo"], showing: 3) == "#maths #exam #demo")
        #expect(TagSummary.text(for: ["maths", "exam", "demo"], showing: 1) == "#maths + 2 more")
        #expect(TagSummary.text(for: ["maths", "exam", "demo"], showing: 0) == "+ 3 more")
        #expect(TagSummary.text(for: [], showing: 0) == "")
    }
}
