import SwiftUI

/// A row when its contents fit across the width, and otherwise one above the other. Large text or a narrow window
/// would make a row of buttons overflow, so it reflows instead.
struct FittingStack<Content: View>: View {
    var spacing: CGFloat?
    @ViewBuilder let content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ScaledHStack(spacing: spacing ?? 8) { content }
            ScaledVStack(alignment: .leading, spacing: spacing ?? 8) { content }
        }
    }
}
