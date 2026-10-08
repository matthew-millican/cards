import SwiftUI

extension View {
    /// The buttons along the bottom of a sheet, in the theme's colours. The system's own sheet toolbar keeps its own
    /// colours and draws every button alike, so sheets use this in its place.
    func sheetActions(@ViewBuilder _ actions: () -> some View) -> some View {
        sheetActions(status: { EmptyView() }, actions)
    }

    /// Like `sheetActions(_:)`, with a line of status on the left, such as the progress of a long task, so it can
    /// be seen however far the sheet is scrolled.
    func sheetActions(@ViewBuilder status: () -> some View, @ViewBuilder _ actions: () -> some View) -> some View {
        let status = status()
        let actions = actions()
        return safeAreaInset(edge: .bottom, spacing: 0) {
            // The status sits beside the buttons where it fits on one line, and above them otherwise, as on a phone.
            ViewThatFits(in: .horizontal) {
                ScaledHStack(spacing: 12) {
                    status.fixedSize()
                    Spacer(minLength: 0)
                    actions
                }
                ScaledVStack(alignment: .leading, spacing: 8) {
                    status
                    ScaledHStack(spacing: 12) {
                        Spacer(minLength: 0)
                        actions
                    }
                }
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
