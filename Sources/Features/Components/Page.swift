import SwiftUI

/// A screen's content as one centred column that scrolls, with the same width, gutters and gaps on every page, so
/// lines stay a comfortable length in a wide window.
struct PageColumn<Content: View>: View {
    private static var maxWidth: CGFloat { 720 }

    /// True to make the column at least as tall as the screen, so a `Spacer` in it can push what follows to the
    /// bottom. Taller content scrolls as usual.
    var fillsHeight = false
    @ViewBuilder let content: Content

    var body: some View {
        Group {
            // Only then is the screen measured: measuring it hides the scrolling from iOS, whose large title then
            // stops shrinking into the bar.
            if fillsHeight {
                GeometryReader { screen in column(minHeight: screen.size.height) }
            } else {
                column(minHeight: nil)
            }
        }
        .background(.pageBackground)
    }

    private func column(minHeight: CGFloat?) -> some View {
        ScrollView {
            ScaledVStack(alignment: .leading, spacing: 24) { content }
                .scaledPadding(.horizontal, 24)
                .scaledPadding(.vertical, 20)
                .frame(minHeight: minHeight, alignment: .top)
                .scaledFrame(maxWidth: Self.maxWidth)
                .frame(maxWidth: .infinity)
        }
    }
}

/// A page's title, a line about it, and anything that belongs under them, such as tags.
struct PageHeader<Detail: View>: View {
    let title: String
    @ViewBuilder let detail: Detail

    var body: some View {
        ScaledVStack(alignment: .leading, spacing: 8) {
            // On the iPad and iPhone the page's navigation title is already shown large above it, and shrinks into
            // the bar as the page scrolls, so the title is not repeated.
            #if os(macOS)
                Text(title).scaledFont(.largeTitle, weight: .bold).accessibilityAddTraits(.isHeader)
            #endif
            detail.foregroundStyle(.secondaryText)
        }
        #if os(iOS)
            // Said outright: a page pushed after one with a small title would otherwise take on its style.
            .navigationBarTitleDisplayMode(.large)
        #endif
    }
}

/// Related content on a rounded panel, with an optional heading and a note about it above.
struct Panel<Content: View>: View {
    private static var corner: CGFloat { 12 }
    private static var outlineWidth: CGFloat { 0.5 }

    private let title: String?
    private let note: String?
    private let content: Content

    init(_ title: String? = nil, note: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.note = note
        self.content = content()
    }

    var body: some View {
        ScaledVStack(alignment: .leading, spacing: 6) {
            ScaledVStack(alignment: .leading, spacing: 2) {
                if let title {
                    Text(title).scaledFont(.headline).foregroundStyle(.secondaryText).accessibilityAddTraits(.isHeader)
                }
                if let note { Text(note).scaledFont(.callout).foregroundStyle(.secondaryText) }
            }
            .scaledPadding(.horizontal, 4)
            ScaledVStack(alignment: .leading, spacing: 12) { content }
                .scaledPadding(.horizontal, 20)
                .scaledPadding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.surface, in: RoundedRectangle(cornerRadius: Self.corner))
                .overlay(
                    RoundedRectangle(cornerRadius: Self.corner).strokeBorder(.divider, lineWidth: Self.outlineWidth))
        }
    }
}

/// Rows on a panel, with a line between each.
struct PanelRows<Item: Identifiable, Row: View>: View {
    let items: [Item]
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        ScaledVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Rectangle().fill(.divider).frame(height: 1) }
                row(item)
                    .scaledPadding(.top, index == 0 ? 0 : 10)
                    .scaledPadding(.bottom, index == items.count - 1 ? 0 : 10)
            }
        }
    }
}
