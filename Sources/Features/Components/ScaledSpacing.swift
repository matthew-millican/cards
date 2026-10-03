import SwiftUI

/// A `VStack` whose spacing grows with the text size.
struct ScaledVStack<Content: View>: View {
    var alignment = HorizontalAlignment.center
    let spacing: CGFloat
    @ViewBuilder let content: Content
    @Environment(\.spacingScale) private var scale

    var body: some View {
        VStack(alignment: alignment, spacing: spacing * scale) { content }
    }
}

/// An `HStack` whose spacing grows with the text size.
struct ScaledHStack<Content: View>: View {
    var alignment = VerticalAlignment.center
    let spacing: CGFloat
    @ViewBuilder let content: Content
    @Environment(\.spacingScale) private var scale

    var body: some View {
        HStack(alignment: alignment, spacing: spacing * scale) { content }
    }
}

extension View {
    /// Padding that grows with the text size.
    func scaledPadding(_ edges: Edge.Set, _ length: CGFloat) -> some View {
        modifier(ScaledPadding(edges: edges, length: length))
    }

    func scaledPadding(_ length: CGFloat) -> some View {
        scaledPadding(.all, length)
    }
}

private struct ScaledPadding: ViewModifier {
    let edges: Edge.Set
    let length: CGFloat
    @Environment(\.spacingScale) private var scale

    func body(content: Content) -> some View {
        content.padding(edges, length * scale)
    }
}
