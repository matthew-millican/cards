public import SwiftUI

/// Renders card text containing Markdown (bold, italic, code, links) and LaTeX (`$…$`, `$$…$$`).
public struct RichText: View {
    private let source: String
    private let baseSize: CGFloat
    @ScaledMetric private var scale: CGFloat = 1

    public init(_ source: String, size: CGFloat = 17) {
        self.source = source
        self.baseSize = size
    }

    private enum Block: Identifiable {
        case flow(id: Int, [RichSegment])
        case display(id: Int, String)

        var id: Int {
            switch self {
            case .flow(let id, _), .display(let id, _): id
            }
        }
    }

    private var blocks: [Block] {
        var result: [Block] = []
        var run: [RichSegment] = []
        func flushRun() {
            if !run.isEmpty {
                result.append(.flow(id: result.count, run))
                run = []
            }
        }
        for segment in RichTextParser.parse(source) {
            if case .displayMath(let latex) = segment {
                flushRun()
                result.append(.display(id: result.count, latex))
            } else {
                run.append(segment)
            }
        }
        flushRun()
        return result
    }

    private var fontSize: CGFloat { baseSize * scale }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks) { block in
                switch block {
                case .flow(_, let segments):
                    flowText(segments).font(.system(size: fontSize)).fixedSize(horizontal: false, vertical: true)
                case .display(_, let latex):
                    displayMath(latex)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(source)
    }

    private func flowText(_ segments: [RichSegment]) -> Text {
        segments.reduce(Text("")) { partial, segment in
            partial + piece(segment)
        }
    }

    private func piece(_ segment: RichSegment) -> Text {
        switch segment {
        case .text(let string):
            return Text(markdown(string))
        case .inlineMath(let latex):
            guard let math = MathRenderer.render(latex, fontSize: fontSize, display: false) else {
                return invalid("$\(latex)$")
            }
            return Text(math.image).baselineOffset(-math.descent)
        case .displayMath:
            return Text("")
        }
    }

    @ViewBuilder
    private func displayMath(_ latex: String) -> some View {
        if let math = MathRenderer.render(latex, fontSize: fontSize * 1.1, display: true) {
            ViewThatFits(in: .horizontal) {
                math.image.frame(maxWidth: .infinity)
                ScrollView(.horizontal, showsIndicators: false) { math.image }
            }
        } else {
            Text(verbatim: "$$\(latex)$$").font(.system(size: fontSize, design: .monospaced)).foregroundStyle(.red)
        }
    }

    private func invalid(_ raw: String) -> Text {
        Text(verbatim: raw).font(.system(size: fontSize, design: .monospaced)).foregroundStyle(.red)
    }

    private func markdown(_ string: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: string, options: options)) ?? AttributedString(string)
    }
}
