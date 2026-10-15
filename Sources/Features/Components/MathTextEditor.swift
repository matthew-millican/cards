import SwiftUI

/// A multi-line text input for card text with a live Markdown + LaTeX preview underneath.
struct MathTextEditor: View {
    let title: String
    @Binding var text: String
    let prompt: String
    var minHeight: CGFloat = 70
    /// Card text, written with LaTeX: ⌘B and ⌘I format it, and autocorrect is off. False for an answer to a card,
    /// which is mostly prose: there the device's own autocorrect setting applies.
    var isCardText = true

    @State private var selection: TextSelection?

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
            Text(title).scaledFont(.subheadline).foregroundStyle(.secondaryText)
            TextEditor(text: $text, selection: $selection)
                .formatsMarkdown(isOn: isCardText, text: $text, selection: $selection)
                .scaledFont(.body)
                // Autocorrect would "fix" LaTeX such as \frac as it is typed.
                .autocorrectionDisabled(isCardText)
                .frame(minHeight: minHeight)
                .scrollContentBackground(.hidden)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text(prompt)
                            .foregroundStyle(.secondaryText)
                            .padding(.leading, Self.textInset.width)
                            .padding(.top, Self.textInset.height)
                            .allowsHitTesting(false)
                    }
                }
                .themedField()
                .accessibilityLabel(title)
                .accessibilityIdentifier("editor-\(title)")
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ScaledVStack(alignment: .leading, spacing: 4) {
                    Text("Preview").scaledFont(.caption).foregroundStyle(.secondaryText)
                    RichText(text)
                }
                .scaledPadding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.chip, in: RoundedRectangle(cornerRadius: 8))
            }
        }
    }
}

struct FormattingHelp: View {
    private static var boldAndItalic: String {
        #if os(iOS)
            "To make selected text bold or italic, tap B or I above the keyboard, or press ⌘B or ⌘I."
        #else
            "To make selected text bold or italic, press ⌘B or ⌘I."
        #endif
    }

    var body: some View {
        Text("Use $…$ for inline maths and $$…$$ for display maths. \(Self.boldAndItalic)")
            .scaledFont(.caption)
            .foregroundStyle(.secondaryText)
    }
}

struct IssueList: View {
    let messages: [String]
    var color: ThemeStyle = .danger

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
