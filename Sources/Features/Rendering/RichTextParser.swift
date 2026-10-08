import Foundation

/// A run of card text: plain Markdown, inline LaTeX (`$…$`) or display LaTeX (`$$…$$`).
enum RichSegment: Equatable {
    case text(String)
    case inlineMath(String)
    case displayMath(String)
}

extension RichSegment {
    /// The LaTeX source of a formula segment; nil for plain text.
    var latex: String? {
        switch self {
        case .text: nil
        case .inlineMath(let source), .displayMath(let source): source
        }
    }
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
                        segments.append(.displayMath(body.trimmingCharacters(in: .whitespacesAndNewlines)))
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
                let body = String(chars[(index + 1)..<close])
                segments.append(plainArithmetic(body).map(RichSegment.text) ?? .inlineMath(body))
                index = close + 1
            } else {
                buffer.append("$")
                index += 1
            }
        }
        flush()
        return segments
    }

    /// Card text where it cannot be drawn, such as in a notification: Markdown without its markers, plain arithmetic
    /// as ordinary text, and any other formula as its LaTeX source.
    static func plainText(_ source: String) -> String {
        let markdown = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return parse(source).map { segment in
            switch segment {
            case .text(let text):
                (try? AttributedString(markdown: text, options: markdown)).map { String($0.characters) } ?? text
            case .inlineMath(let latex), .displayMath(let latex): plainArithmetic(latex) ?? latex
            }
        }
        .joined()
    }

    /// A formula that is only numbers and arithmetic, such as `15+4`, as ordinary text, so it is not set in the maths
    /// font in the middle of a sentence. It is spaced as LaTeX would space it, with a true minus sign. Nil for any
    /// other formula.
    static func plainArithmetic(_ latex: String) -> String? {
        let allowed = Set("0123456789+-=.,() ")
        guard latex.contains(where: \.isNumber), latex.allSatisfy(allowed.contains) else { return nil }
        var result = ""
        for char in latex where char != " " {
            switch char {
            case "+", "=": result += " \(char) "
            // A minus after a number or a bracket subtracts; anywhere else it makes a number negative.
            case "-": result += result.last.map { $0.isNumber || $0 == ")" } == true ? " \u{2212} " : "\u{2212}"
            default: result.append(char)
            }
        }
        return result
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
