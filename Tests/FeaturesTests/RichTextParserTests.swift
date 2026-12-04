import Testing

@testable import Features

@Suite("RichTextParser")
struct RichTextParserTests {
    private func parse(_ text: String) -> [RichSegment] { RichTextParser.parse(text) }

    @Test("plain text is a single text segment")
    func plain() {
        #expect(parse("Hello *world*") == [.text("Hello *world*")])
        #expect(parse("").isEmpty)
    }

    @Test("inline maths is split out of surrounding text")
    func inline() {
        #expect(parse("Solve $x^2=4$ now") == [.text("Solve "), .inlineMath("x^2=4"), .text(" now")])
        #expect(parse("$a$") == [.inlineMath("a")])
    }

    @Test("a formula of only numbers and arithmetic becomes ordinary text, spaced, with a true minus sign")
    func plainArithmetic() {
        #expect(parse("What is $15+4$?") == [.text("What is "), .text("15 + 4"), .text("?")])
        #expect(parse("$-3 - (2-1) = -4$") == [.text("\u{2212}3 \u{2212} (2 \u{2212} 1) = \u{2212}4")])
        #expect(parse("$x+1$") == [.inlineMath("x+1")])
        #expect(parse("$($") == [.inlineMath("(")], "needs a number to count as arithmetic")
    }

    @Test("display maths is split out and trimmed")
    func display() {
        #expect(
            parse("Given $$ \\int_0^1 x\\,dx $$ find it") == [
                .text("Given "), .displayMath("\\int_0^1 x\\,dx"), .text(" find it"),
            ])
    }

    @Test("several formulas in one string")
    func multiple() {
        #expect(parse("$a$ and $b$") == [.inlineMath("a"), .text(" and "), .inlineMath("b")])
    }

    @Test("currency is not maths")
    func currency() {
        #expect(parse("It costs $5 and $10 total") == [.text("It costs $5 and $10 total")])
        #expect(parse("Pay $ 5 now") == [.text("Pay $ 5 now")])
    }

    @Test("escaped dollar is literal and never opens maths")
    func escaped() {
        #expect(parse("Price is \\$5 or \\$6") == [.text("Price is $5 or $6")])
        #expect(parse("\\$x$") == [.text("$x$")])
    }

    @Test("a backslash-dollar inside maths does not close it")
    func escapedInsideMath() {
        #expect(parse("$a \\$ b$") == [.inlineMath("a \\$ b")])
    }

    @Test("unmatched dollar signs stay literal")
    func unmatched() {
        #expect(parse("only $ one") == [.text("only $ one")])
        #expect(parse("open $x never closed") == [.text("open $x never closed")])
        #expect(parse("$$ unclosed") == [.text("$$ unclosed")])
    }

    @Test("empty display block is literal")
    func emptyDisplay() {
        #expect(parse("$$  $$") == [.text("$$  $$")])
    }

    @Test("inline maths may not span a blank line")
    func noBlankLineSpan() {
        #expect(parse("$a\n\nb$") == [.text("$a\n\nb$")])
        #expect(parse("$a\nb$") == [.inlineMath("a\nb")])
    }

    @Test("closing dollar followed by a digit does not close")
    func digitAfterClose() {
        #expect(parse("$x$5") == [.text("$x$5")])
    }

    // MARK: Charts

    private let chart =
        #"{"type": "line", "title": "Loss", "x": {"label": "x"}, "y": {"label": "y"}, "#
        + #""series": [{"name": "A", "points": [{"x": 1, "y": 2}]}]}"#

    @Test("a chart block is a segment of its own, and dollar signs in it are not maths")
    func chartBlock() {
        let text = "Why does $L$ rise?\n```chart\n\(chart)\n```\nCosts $5."
        #expect(
            parse(text) == [
                .text("Why does "), .inlineMath("L"), .text(" rise?"), .chart(chart), .text("Costs $5."),
            ])
        let priced = "```chart\n{\"title\": \"$x$\"}\n```"
        #expect(parse(priced) == [.chart(#"{"title": "$x$"}"#)])
    }

    @Test("a chart block left open is plain text")
    func openBlock() {
        #expect(parse("```chart\n{}") == [.text("```chart\n{}")])
    }

    @Test("where a chart cannot be drawn it is a stand-in: [chart] in a notification, its name in a list")
    func chartStandIns() {
        let text = "Look:\n```chart\n\(chart)\n```"
        #expect(RichTextParser.plainText(text) == "Look:\n[chart]")
        #expect(RichTextParser.summarisingCharts(text) == "Look:\n[chart: Loss]")
    }
}
