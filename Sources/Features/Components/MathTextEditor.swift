import SwiftUI

/// A multi-line text input for card text with a live Markdown + LaTeX preview underneath.
struct MathTextEditor: View {
    let title: String
    @Binding var text: String
    let prompt: String
    var minHeight: CGFloat = 70

    /// Where TextEditor draws its first character, so the placeholder lines up with the cursor.
    private static var textInset: CGSize {
        #if os(iOS)
            CGSize(width: 5, height: 8)
        #else
            CGSize(width: 5, height: 0)
        #endif
    }

    var body: some View {
        ScaledVStack(alignment: .leading, spacing: 6) {
            Text(title).scaledFont(.subheadline).foregroundStyle(.secondary)
            TextEditor(text: $text)
                .scaledFont(.body)
                .frame(minHeight: minHeight)
                .scrollContentBackground(.hidden)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(prompt)
                            .foregroundStyle(.tertiary)
                            .padding(.leading, Self.textInset.width)
                            .padding(.top, Self.textInset.height)
                            .allowsHitTesting(false)
                    }
                }
                .scaledPadding(6)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel(title)
                .accessibilityIdentifier("editor-\(title)")
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ScaledVStack(alignment: .leading, spacing: 4) {
                    Text("Preview").scaledFont(.caption).foregroundStyle(.tertiary)
                    RichText(text)
                }
                .scaledPadding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }
}

struct FormattingHelp: View {
    var body: some View {
        Text("Use $…$ for inline maths and $$…$$ for display maths. **bold**, *italic* and `code` also work.")
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
    }
}

struct IssueList: View {
    let messages: [String]
    var color: Color = .red

    var body: some View {
        if !messages.isEmpty {
            ScaledVStack(alignment: .leading, spacing: 4) {
                ForEach(messages, id: \.self) { message in
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .scaledFont(.callout)
                        .foregroundStyle(color)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("issueList")
        }
    }
}
