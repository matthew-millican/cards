import SwiftUI

extension Binding {
    /// A Bool that is true while the optional holds a value; setting it to false clears the value.
    func isPresent<Wrapped>() -> Binding<Bool> where Value == Wrapped? {
        // Binding predates Sendable; it is only ever read and written on the main actor.
        nonisolated(unsafe) let source = self
        return Binding<Bool>(get: { source.wrappedValue != nil }, set: { if !$0 { source.wrappedValue = nil } })
    }
}

extension View {
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert("Something went wrong", isPresented: message.isPresent()) {
            Button("OK") {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }

    /// A sheet's title. On the iPad and iPhone it is small, in the bar: a sheet has no room for a large one, and
    /// iOS would leave a gap for it above anything pinned to the top.
    func sheetTitle(_ title: String) -> some View {
        navigationTitle(title)
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
    }

    /// Wraps an editor form in a navigation stack with Cancel/Save, an unsaved-changes guard and an error alert.
    func editorChrome(
        title: String, isDirty: Bool, isSaving: Bool, errorMessage: Binding<String?>,
        save: @escaping () async -> Bool
    ) -> some View {
        modifier(
            EditorChrome(
                title: title, isDirty: isDirty, isSaving: isSaving, errorMessage: errorMessage,
                save: save))
    }
}

private struct EditorChrome: ViewModifier {
    let title: String
    let isDirty: Bool
    let isSaving: Bool
    @Binding var errorMessage: String?
    let save: () async -> Bool

    @State private var confirmDiscard = false
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        NavigationStack {
            content
                .formStyle(.grouped)
                .themedToolbar()
                .sheetTitle(title)
                .sheetActions {
                    Button("Cancel") {
                        if isDirty { confirmDiscard = true } else { dismiss() }
                    }
                    .keyboardShortcut(.cancelAction)
                    Button("Save") {
                        Task { if await save() { dismiss() } }
                    }
                    .buttonStyle(.prominent)
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(isSaving)
                    .accessibilityIdentifier("saveButton")
                }
                .interactiveDismissDisabled(isDirty)
                .confirmationDialog("Discard your changes?", isPresented: $confirmDiscard) {
                    Button("Discard Changes", role: .destructive) { dismiss() }
                    Button("Keep Editing", role: .cancel) {}
                }
                .errorAlert($errorMessage)
        }
    }
}
