import Domain
import Foundation

/// Problems with the LaTeX in a card's text, for display as warnings. They do not stop a card being saved.
enum LaTeXCheck {
    /// One line per formula that cannot be drawn, such as `"\\frac{1}{": Missing closing brace`, then one per word
    /// outside `$…$` that looks like maths, which shows as raw characters. Each is listed once.
    @MainActor
    static func problems(in card: Card) -> [String] {
        var seen = Set<String>()
        let segments = texts(of: card).flatMap(RichTextParser.parse)
        let formulas: [String] = segments.compactMap(\.latex).compactMap { latex in
            guard let problem = MathRenderer.validationError(latex), seen.insert(latex).inserted else { return nil }
            return "\"\(latex)\": \(problem)"
        }
        let rawMaths: [String] = segments.flatMap(mathsOutsideDollars).compactMap { word in
            seen.insert(word).inserted ? "\"\(word)\": looks like maths outside $…$" : nil
        }
        return formulas + rawMaths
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

    /// Every piece of text on the card that may hold LaTeX.
    private static func texts(of card: Card) -> [String] {
        let content: [String] =
            switch card.content {
            case .multipleChoice(let prompt, let options, _): [prompt] + options.map(\.text)
            case .freeText(let prompt, let reference, let notes): [prompt, reference, notes ?? ""]
            }
        return content + [card.explanation ?? ""]
    }
}
