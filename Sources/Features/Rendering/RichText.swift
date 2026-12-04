public import SwiftUI

/// Renders card text containing Markdown (bold, italic, code, links), LaTeX (`$…$`, `$$…$$`) and charts.
public struct RichText: View {
    private enum Block {
        case paragraph([RichSegment])
        case display(String)
        case chart(String)
    }

    private let source: String
    private let baseSize: CGFloat
    @Environment(\.textScale) private var scale

    public init(_ source: String, size: CGFloat = 17) {
        self.source = source
        self.baseSize = size
    }

    private var fontSize: CGFloat { baseSize * scale }

    /// Consecutive text and inline maths flow together; each display formula and chart stands alone.
    private var blocks: [Block] {
        var result: [Block] = []
        var run: [RichSegment] = []
        for segment in RichTextParser.parse(source) {
            let block: Block? =
                switch segment {
                case .displayMath(let latex): .display(latex)
                case .chart(let json): .chart(json)
                case .text, .inlineMath: nil
                }
            if let block {
                if !run.isEmpty { result.append(.paragraph(run)) }
                run = []
                result.append(block)
            } else {
                run.append(segment)
            }
        }
        if !run.isEmpty { result.append(.paragraph(run)) }
        return result
    }

    public var body: some View {
        let blocks = blocks
        let hasCharts = blocks.contains { if case .chart = $0 { true } else { false } }
        ScaledVStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let segments):
                    segments.reduce(Text("")) { $0 + text(for: $1) }
                        .font(.system(size: fontSize))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(segments.map { $0.latex ?? Self.plain($0) }.joined())
                case .display(let latex):
                    display(latex).accessibilityLabel(latex)
                case .chart(let json):
                    ChartBlockView(json: json)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Text alone is read as one, from its source. With a chart, each part is read on its own, so VoiceOver
        // describes the chart and its data rather than reading out its JSON.
        .accessibilityElement(children: hasCharts ? .contain : .ignore)
        .accessibilityLabel(hasCharts ? "" : source)
    }

    /// A text segment's words, for VoiceOver.
    private static func plain(_ segment: RichSegment) -> String {
        if case .text(let text) = segment { text } else { "" }
    }

    private func text(for segment: RichSegment) -> Text {
        switch segment {
        case .text(let string):
            let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
            return Text((try? AttributedString(markdown: string, options: options)) ?? AttributedString(string))
        case .chart:
            // Charts are blocks of their own (`blocks`), never part of a run of text.
            return Text("")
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
