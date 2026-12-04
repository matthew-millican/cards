import Domain
import Foundation

/// Problems with the formatting in a card's text, for display as warnings: formulas and charts that cannot be drawn,
/// and maths written outside `$…$`. They do not stop a card being saved.
enum FormattingCheck {
    /// One line per formula that cannot be drawn, such as `"\\frac{1}{": Missing closing brace`, then one per chart
    /// that cannot be drawn or is where charts cannot go, then one per word outside `$…$` that looks like maths, which
    /// shows as raw characters. Each is listed once.
    @MainActor
    static func problems(in card: Card) -> [String] {
        var seen = Set<String>()
        let fields = fields(of: card)
        let segments = fields.flatMap { RichTextParser.parse($0.text) }
        let formulas: [String] = segments.compactMap(\.latex).compactMap { latex in
            guard let problem = MathRenderer.validationError(latex), seen.insert(latex).inserted else { return nil }
            return "\"\(latex)\": \(problem)"
        }
        let charts: [String] = fields.flatMap { field in
            RichTextParser.parse(field.text).compactMap(\.chart).compactMap { json in
                let problem =
                    field.allowsCharts
                    ? ChartSpec.parse(json).failure?.reason : "Charts can't go in answer options or grading notes."
                return problem.flatMap { seen.insert($0).inserted ? "Chart: \($0)" : nil }
            }
        }
        let rawMaths: [String] = segments.flatMap(mathsOutsideDollars).compactMap { word in
            seen.insert(word).inserted ? "\"\(word)\": looks like maths outside $…$" : nil
        }
        return formulas + charts + rawMaths
    }

    /// The words of plain text that look like maths: with a subscript or superscript in braces (`w_{k-1}`, `x^{2}`), a
    /// LaTeX command (`\\frac`), or a letter with a numbered subscript (`x_1`). `file_name` and prices are not.
    static func mathsOutsideDollars(_ segment: RichSegment) -> [String] {
        guard case .text(let text) = segment else { return [] }
        let looksLikeMaths = #/_\{|\^\{|\\[A-Za-z]+|[A-Za-z]_[0-9]/#
        return text.split(whereSeparator: \.isWhitespace)
            .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:")) }
            .filter { $0.contains(looksLikeMaths) }
    }

    /// Every piece of text on the card, and whether a chart may go in it: in the question, the reference answer and
    /// the explanation, but not in an option, where it would be too small to choose between, nor in grading notes.
    private static func fields(of card: Card) -> [(text: String, allowsCharts: Bool)] {
        let content: [(String, Bool)] =
            switch card.content {
            case .multipleChoice(let prompt, let options, _): [(prompt, true)] + options.map { ($0.text, false) }
            case .freeText(let prompt, let reference, let notes):
                [(prompt, true), (reference, true), (notes ?? "", false)]
            }
        return content.map { (text: $0.0, allowsCharts: $0.1) } + [(text: card.explanation ?? "", allowsCharts: true)]
    }
}

extension Result {
    /// The error of a failure; nil for a success.
    fileprivate var failure: Failure? {
        if case .failure(let error) = self { error } else { nil }
    }
}
