import Testing

@testable import Features

@MainActor
@Suite("MathRenderer")
struct MathRendererTests {
    @Test("valid LaTeX renders, inline and display")
    func rendersValid() {
        #expect(MathRenderer.render("x^2", fontSize: 17, display: false) != nil)
        #expect(MathRenderer.render("\\int_0^1 x\\,dx", fontSize: 17, display: true) != nil)
    }

    @Test("invalid LaTeX does not render")
    func rejectsInvalid() {
        #expect(MathRenderer.render("\\frac{1", fontSize: 17, display: false) == nil)
    }

    @Test("validationError reports a message only for invalid LaTeX")
    func validation() {
        #expect(MathRenderer.validationError("\\frac{a}{b}") == nil)
        #expect(MathRenderer.validationError("\\frac{1") != nil)
        #expect(MathRenderer.validationError("\\notacommand") != nil)
    }

    @Test("descent is non-negative and larger for formulas that drop below the baseline")
    func descent() throws {
        let flat = try #require(MathRenderer.render("x", fontSize: 17, display: false))
        let deep = try #require(MathRenderer.render("\\frac{a}{b}", fontSize: 17, display: true))
        #expect(flat.descent >= 0)
        #expect(deep.descent > flat.descent)
    }

    @Test("each command SwiftMath lacks is drawn, and passes the LaTeX check")
    func substitutedCommands() {
        let formulas = [
            "P(E_1),\\dots,P(E_n)", "a,\\dotsc,b", "a+\\dotsb+b", "a\\dotsm b", "p\\implies q", "\\varnothing",
            "\\dfrac{a}{b}", "\\tfrac{a}{b}", "\\boldsymbol{x}", "\\operatorname{rank}A", "\\lvert x\\rvert",
            "\\lVert x\\rVert",
        ]
        for formula in formulas {
            #expect(MathRenderer.render(formula, fontSize: 17, display: false) != nil, "\(formula)")
            #expect(MathRenderer.validationError(formula) == nil, "\(formula)")
        }
    }

    @Test("a command is swapped only as a whole word, and a line break is not read as a command")
    func wholeWordsOnly() {
        #expect(LaTeXSubstitutions.drawable("\\dots") == "\\ldots")
        #expect(LaTeXSubstitutions.drawable("\\dotsx") == "\\dotsx")
        #expect(LaTeXSubstitutions.drawable("\\impliesto") == "\\impliesto")
        #expect(LaTeXSubstitutions.drawable("a\\\\dots") == "a\\\\dots")
        #expect(LaTeXSubstitutions.drawable("\\lvert x\\rvert") == "| x|")
        #expect(LaTeXSubstitutions.drawable("plain text, dots") == "plain text, dots")
    }

    @Test("a command that is not in the table still fails")
    func unknownStillFails() {
        #expect(MathRenderer.render("\\notacommand", fontSize: 17, display: false) == nil)
    }
}
