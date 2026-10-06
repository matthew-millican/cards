import SwiftUI

/// A search box whose icon and text follow the text size; the system's search field keeps both small on the Mac.
/// ⌘F moves into it, and Escape or the clear button empties it.
struct SearchField: View {
    let prompt: String
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        ScaledHStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondaryText).accessibilityHidden(true)
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(.secondaryText))
                .labelsHidden()
                .focused($isFocused)
                #if os(macOS)
                    .onExitCommand { text = "" }
                #endif
                .accessibilityIdentifier("searchField")
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .scaledFont(.body)
        .themedField()
        .background {
            Button("Search") { isFocused = true }
                .keyboardShortcut("f")
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }
}
