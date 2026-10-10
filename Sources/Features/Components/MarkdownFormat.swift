/// Bold or italic in card text, which is Markdown: `*italic*`, `**bold**` and `***both***`.
enum MarkdownFormat {
    case bold
    case italic

    /// How many asterisks it puts on each side of the text.
    private var weight: Int { self == .bold ? 2 : 1 }

    /// Whether text with this many asterisks on each side has this format: one is italic, two bold, three both.
    private func isIn(run asterisks: Int) -> Bool {
        self == .bold ? asterisks >= 2 : asterisks % 2 == 1
    }

    /// The text with the selection given this format, or without it if it already has it, and the selection after.
    /// Positions count characters. Nil when nothing should change: the selection is only spaces, or is inside maths,
    /// where an asterisk means something else.
    func toggled(in text: String, selection: Range<Int>) -> (text: String, selection: Range<Int>)? {
        var characters = Array(text)
        var start = selection.lowerBound
        var end = selection.upperBound
        // Spaces stay outside the markers, since Markdown does not draw bold or italic that touches a space inside.
        while start < end && characters[start].isWhitespace { start += 1 }
        while end > start && characters[end - 1].isWhitespace { end -= 1 }
        // A selection that takes in its own markers, such as all of `**word**`, is read as the text between them.
        let leading = characters[start..<end].prefix { $0 == "*" }.count
        let trailing = characters[start..<end].reversed().prefix { $0 == "*" }.count
        let inner = min(leading, trailing)
        if inner > 0 && inner * 2 < end - start {
            start += inner
            end -= inner
        }
        let onlySpaces = start == end && !selection.isEmpty
        if onlySpaces || Self.isInsideMaths(characters, at: start) || Self.isInsideMaths(characters, at: end) {
            return nil
        }

        let before = characters[..<start].reversed().prefix { $0 == "*" }.count
        let after = characters[end...].prefix { $0 == "*" }.count
        let markers = Array(repeating: Character("*"), count: weight)
        if isIn(run: min(before, after, 3)) {
            characters.removeSubrange(end..<end + weight)
            characters.removeSubrange(start - weight..<start)
            return (String(characters), start - weight..<end - weight)
        }
        characters.insert(contentsOf: markers, at: end)
        characters.insert(contentsOf: markers, at: start)
        return (String(characters), start + weight..<end + weight)
    }

    /// Whether the position is between `$…$` or `$$…$$`.
    private static func isInsideMaths(_ characters: [Character], at position: Int) -> Bool {
        var inside = false
        var index = 0
        while index < position {
            switch characters[index] {
            case "\\":
                index += 1
            case "$":
                inside.toggle()
                if index + 1 < position && characters[index + 1] == "$" { index += 1 }
            default:
                break
            }
            index += 1
        }
        return inside
    }
}
