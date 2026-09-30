/// A run of card text: plain Markdown, inline LaTeX (`$…$`) or display LaTeX (`$$…$$`).
enum RichSegment: Equatable {
    case text(String)
    case inlineMath(String)
    case displayMath(String)
}

/// Splits text into Markdown and LaTeX segments.
///
/// Rules (chosen so ordinary prose with dollar signs is not mistaken for maths):
/// - `\$` is a literal dollar sign.
/// - `$$…$$` is display maths.
/// - `$…$` is inline maths only if the opening `$` is followed by a non-space, the closing `$`
///   is preceded by a non-space and not followed by a digit, and there is no blank line between them.
///   So "costs $5 and $10" stays plain text.
/// - A `$` that never finds its partner is a literal dollar sign.
enum RichTextParser {
    static func parse(_ source: String) -> [RichSegment] {
        let chars = Array(source)
        var segments: [RichSegment] = []
        var buffer = ""
        var index = 0

        func flush() {
            if !buffer.isEmpty {
                segments.append(.text(buffer))
                buffer = ""
            }
        }

        while index < chars.count {
            let char = chars[index]

            if char == "\\", index + 1 < chars.count, chars[index + 1] == "$" {
                buffer.append("$")
                index += 2
                continue
            }

            guard char == "$" else {
                buffer.append(char)
                index += 1
                continue
            }

            if index + 1 < chars.count, chars[index + 1] == "$" {
                if let close = findDisplayClose(chars, from: index + 2) {
                    let body = String(chars[(index + 2)..<close])
                    if !body.allSatisfy(\.isWhitespace) {
                        flush()
                        segments.append(.displayMath(body.trimmingWhitespace()))
                        index = close + 2
                        continue
                    }
                }
                buffer.append("$$")
                index += 2
                continue
            }

            if let close = findInlineClose(chars, openIndex: index) {
                flush()
                segments.append(.inlineMath(String(chars[(index + 1)..<close])))
                index = close + 1
            } else {
                buffer.append("$")
                index += 1
            }
        }
        flush()
        return segments
    }

    /// Index of the first `$` of a closing `$$`, skipping escaped characters.
    private static func findDisplayClose(_ chars: [Character], from start: Int) -> Int? {
        var index = start
        while index < chars.count {
            if chars[index] == "\\" {
                index += 2
                continue
            }
            if chars[index] == "$", index + 1 < chars.count, chars[index + 1] == "$" { return index }
            index += 1
        }
        return nil
    }

    private static func findInlineClose(_ chars: [Character], openIndex: Int) -> Int? {
        let start = openIndex + 1
        guard start < chars.count, !chars[start].isWhitespace, chars[start] != "$" else { return nil }
        var index = start
        var newlines = 0
        while index < chars.count {
            let char = chars[index]
            if char == "\\" {
                index += 2
                continue
            }
            if char == "\n" {
                newlines += 1
                if newlines > 1 { return nil }
            }
            if char == "$" {
                let previous = chars[index - 1]
                let next: Character? = index + 1 < chars.count ? chars[index + 1] : nil
                let nextIsDigit = next?.isNumber ?? false
                if !previous.isWhitespace, !nextIsDigit { return index }
            }
            index += 1
        }
        return nil
    }
}

extension String {
    fileprivate func trimmingWhitespace() -> String {
        var scalars = Substring(self)
        while let first = scalars.first, first.isWhitespace { scalars.removeFirst() }
        while let last = scalars.last, last.isWhitespace { scalars.removeLast() }
        return String(scalars)
    }
}
