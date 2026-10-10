import Testing

@testable import Features

@Suite("Bold and italic in card text")
struct MarkdownFormatTests {
    /// Applies the format to the part of `text` between the characters `[` and `]`, which are not part of the text.
    /// The result shows the selection afterwards in the same way, so a test reads as before and after.
    private func apply(_ format: MarkdownFormat, to marked: String) -> String? {
        let characters = Array(marked)
        guard let open = characters.firstIndex(of: "["), let close = characters.firstIndex(of: "]") else { return nil }
        let text = String(characters[..<open] + characters[(open + 1)..<close] + characters[(close + 1)...])
        guard let result = format.toggled(in: text, selection: open..<(close - 1)) else { return nil }
        var shown = Array(result.text)
        shown.insert("]", at: result.selection.upperBound)
        shown.insert("[", at: result.selection.lowerBound)
        return String(shown)
    }

    @Test("bold and italic wrap the selection, which stays selected")
    func wraps() {
        #expect(apply(.bold, to: "a [word] b") == "a **[word]** b")
        #expect(apply(.italic, to: "a [word] b") == "a *[word]* b")
    }

    @Test("pressing it again removes the format")
    func unwraps() {
        #expect(apply(.bold, to: "a **[word]** b") == "a [word] b")
        #expect(apply(.italic, to: "a *[word]* b") == "a [word] b")
    }

    @Test("a selection that takes in its markers is read as the text between them")
    func selectedMarkers() {
        #expect(apply(.bold, to: "a [**word**] b") == "a [word] b")
        #expect(apply(.italic, to: "a [***word***] b") == "a **[word]** b")
        #expect(apply(.bold, to: "[*]") == "**[*]**", "a lone asterisk is text")
    }

    @Test("bold on italic text makes both, and each can then be removed alone")
    func combined() {
        #expect(apply(.bold, to: "*[word]*") == "***[word]***")
        #expect(apply(.italic, to: "**[word]**") == "***[word]***")
        #expect(apply(.italic, to: "***[word]***") == "**[word]**")
        #expect(apply(.bold, to: "***[word]***") == "*[word]*")
    }

    @Test("spaces stay outside the markers")
    func spaces() {
        #expect(apply(.bold, to: "a[ word ]b") == "a **[word]** b")
        #expect(apply(.bold, to: "a[ ]b") == nil)
    }

    @Test("with nothing selected, an empty pair of markers is put in and the cursor placed between them")
    func emptySelection() {
        #expect(apply(.bold, to: "a []b") == "a **[]**b")
        #expect(apply(.italic, to: "a []b") == "a *[]*b")
        #expect(apply(.bold, to: "a **[]**b") == "a []b")
    }

    @Test("a selection inside maths is left alone, inline or display")
    func maths() {
        #expect(apply(.bold, to: "if $x [+] y$ then") == nil)
        #expect(apply(.italic, to: "$$a [=] b$$") == nil)
        #expect(apply(.bold, to: "$x$ and [text] and $y$") == "$x$ and **[text]** and $y$")
        #expect(apply(.bold, to: "costs \\$5 and [more]") == "costs \\$5 and **[more]**")
    }

    @Test("the keyboard and the buttons work on the characters, not on bytes")
    func characters() {
        #expect(apply(.bold, to: "é [naïve 🙂] ü") == "é **[naïve 🙂]** ü")
    }
}
