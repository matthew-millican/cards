public import SwiftUI

extension FocusedValues {
    /// Formats the selection in the text field being edited, if there is one.
    @Entry var formatMarkdown: ((MarkdownFormat) -> Void)?
}

extension View {
    /// Lets ⌘B and ⌘I, the Format menu and the buttons above the keyboard format the selected text in this field.
    func formatsMarkdown(isOn: Bool = true, text: Binding<String>, selection: Binding<TextSelection?>) -> some View {
        focusedValue(\.formatMarkdown, isOn ? { $0.format(in: text, selection: selection) } : nil)
    }
}

extension MarkdownFormat {
    /// Applies the format to the selected text of a field, and keeps the same text selected.
    fileprivate func format(in text: Binding<String>, selection: Binding<TextSelection?>) {
        guard case .selection(let range)? = selection.wrappedValue?.indices else { return }
        let current = text.wrappedValue
        let start = current.distance(from: current.startIndex, to: range.lowerBound)
        let end = current.distance(from: current.startIndex, to: range.upperBound)
        guard let formatted = toggled(in: current, selection: start..<end) else { return }
        text.wrappedValue = formatted.text
        let lower = formatted.text.index(formatted.text.startIndex, offsetBy: formatted.selection.lowerBound)
        let upper = formatted.text.index(formatted.text.startIndex, offsetBy: formatted.selection.upperBound)
        selection.wrappedValue = TextSelection(range: lower..<upper)
    }
}

/// The Format menu, which on the Mac and on an iPad with a keyboard holds the keys for bold and italic.
public struct FormatCommands: Commands {
    @FocusedValue(\.formatMarkdown) private var format

    public init() {}

    public var body: some Commands {
        CommandGroup(replacing: .textFormatting) {
            Button("Bold") { format?(.bold) }
                .keyboardShortcut("b")
                .disabled(format == nil)
            Button("Italic") { format?(.italic) }
                .keyboardShortcut("i")
                .disabled(format == nil)
        }
    }
}

#if os(iOS)
    /// Bold and italic buttons for above the keyboard, where there are no keys for them.
    struct FormatBar: ToolbarContent {
        @FocusedValue(\.formatMarkdown) private var format

        var body: some ToolbarContent {
            ToolbarItemGroup(placement: .keyboard) {
                Button("Bold", systemImage: "bold") { format?(.bold) }
                Button("Italic", systemImage: "italic") { format?(.italic) }
                Spacer()
            }
        }
    }
#endif
