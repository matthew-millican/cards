public import SwiftUI

/// Renders card text containing Markdown (bold, italic, code, links) and LaTeX (`$…$`, `$$…$$`).
public struct RichText: View {
    private enum Block {
        case paragraph([RichSegment])
        case display(String)
    }

    private let source: String
    private let baseSize: CGFloat
    @Environment(\.textScale) private var scale

    public init(_ source: String, size: CGFloat = 17) {
        self.source = source
        self.baseSize = size
    }

    private var fontSize: CGFloat { baseSize * scale }

    /// Consecutive text and inline maths flow together; each display formula stands alone.
    private var blocks: [Block] {
        var result: [Block] = []
        var run: [RichSegment] = []
        for segment in RichTextParser.parse(source) {
            if case .displayMath(let latex) = segment {
                if !run.isEmpty { result.append(.paragraph(run)) }
                run = []
                result.append(.display(latex))
            } else {
                run.append(segment)
            }
        }
        if !run.isEmpty { result.append(.paragraph(run)) }
        return result
    }

    public var body: some View {
        ScaledVStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let segments):
                    segments.reduce(Text("")) { $0 + text(for: $1) }
                        .font(.system(size: fontSize))
                        .fixedSize(horizontal: false, vertical: true)
                case .display(let latex):
                    display(latex)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(source)
    }

    private func text(for segment: RichSegment) -> Text {
        switch segment {
        case .text(let string):
            let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            return Text((try? AttributedString(markdown: string, options: options)) ?? AttributedString(string))
        case .inlineMath(let latex), .displayMath(let latex):
            guard let math = MathRenderer.render(latex, fontSize: fontSize, display: false) else {
                return invalid("$\(latex)$")
            }
            return Text(math.image).baselineOffset(-math.descent)
        }
    }

    @ViewBuilder
    private func display(_ latex: String) -> some View {
        if let math = MathRenderer.render(latex, fontSize: fontSize * 1.1, display: true) {
            ViewThatFits(in: .horizontal) {
                math.image.frame(maxWidth: .infinity)
                ScrollView(.horizontal, showsIndicators: false) { math.image }
            }
        } else {
            invalid("$$\(latex)$$")
        }
    }

    private func invalid(_ raw: String) -> Text {
        Text(verbatim: raw).font(.system(size: fontSize, design: .monospaced)).foregroundStyle(.danger)
    }
}
