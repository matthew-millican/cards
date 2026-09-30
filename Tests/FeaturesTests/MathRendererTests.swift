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
}
