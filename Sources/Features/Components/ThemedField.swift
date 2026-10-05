import SwiftUI

extension View {
    /// A text field's box: the page colour inside an outline that is clear against the panel, so the field can be
    /// found. Form fields on the Mac otherwise have no edge of their own.
    func themedField() -> some View {
        modifier(ThemedField())
    }
}

private struct ThemedField: ViewModifier {
    private static let corner: CGFloat = 8

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .scaledPadding(6)
            .background(.pageBackground, in: RoundedRectangle(cornerRadius: Self.corner))
            .overlay(RoundedRectangle(cornerRadius: Self.corner).strokeBorder(.outline))
    }
}
