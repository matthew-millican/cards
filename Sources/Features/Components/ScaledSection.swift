import SwiftUI

/// A section of a list or form whose header, rows and footer follow the text size. On the Mac a list sets its own
/// fonts and ignores the size set around it, so each section sets them again.
struct ScaledSection<Content: View, Header: View, Footer: View>: View {
    private let content: Content
    private let header: Header
    private let footer: Footer

    init(
        @ViewBuilder content: () -> Content, @ViewBuilder header: () -> Header = { EmptyView() },
        @ViewBuilder footer: () -> Footer = { EmptyView() }
    ) {
        self.content = content()
        self.header = header()
        self.footer = footer()
    }

    init(_ title: String, @ViewBuilder content: () -> Content) where Header == Text, Footer == EmptyView {
        self.init(content: content, header: { Text(title) }, footer: { EmptyView() })
    }

    var body: some View {
        Section {
            content.listRowBackground(Rectangle().fill(.surface))
        } header: {
            header.scaledFont(.subheadline, weight: .semibold)
        } footer: {
            footer.scaledFont(.caption)
        }
        .scaledFont(.body)
        #if os(macOS)
            .buttonStyle(ScaledButtonStyle())
        #endif
    }
}
