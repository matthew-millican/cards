import Domain

/// Problems with the LaTeX in a card's text, for display as warnings. They do not stop a card being saved.
enum LaTeXCheck {
    /// One line per formula that cannot be drawn, such as `"\\frac{1}{": Missing closing brace`, each listed once.
    @MainActor
    static func problems(in card: Card) -> [String] {
        var seen = Set<String>()
        return texts(of: card).flatMap(RichTextParser.parse).compactMap(\.latex).compactMap { latex in
            guard let problem = MathRenderer.validationError(latex), seen.insert(latex).inserted else { return nil }
            return "\"\(latex)\": \(problem)"
        }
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
