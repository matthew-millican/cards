import SwiftUI

extension View {
    /// The buttons along the bottom of a sheet, in the theme's colours. The system's own sheet toolbar keeps its own
    /// colours and draws every button alike, so sheets use this in its place.
    func sheetActions(@ViewBuilder _ actions: () -> some View) -> some View {
        let actions = actions()
        return safeAreaInset(edge: .bottom, spacing: 0) {
            ScaledHStack(spacing: 12) {
                Spacer(minLength: 0)
                actions
            }
            .scaledPadding(.horizontal, 20)
            .scaledPadding(.vertical, 12)
            .background(.pageBackground)
            .overlay(alignment: .top) { Rectangle().fill(.divider).frame(height: 1) }
        }
    }
}

/// "Done", closing a sheet that has nothing to save. Return also closes it.
struct SheetDoneButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button("Done") { dismiss() }
            .buttonStyle(.prominent)
            .keyboardShortcut(.defaultAction)
    }
}
