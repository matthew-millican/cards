import SwiftUI

extension EnvironmentValues {
    /// Closes the menu that is open around a view, if there is one.
    @Entry var closeMenu: () -> Void = {}
}

/// A toolbar button that opens a list of actions. The system's toolbar menus ignore the text size on the Mac, so
/// there this draws its own, and every button in the content becomes a row that closes the menu once it is used.
/// On the iPad and iPhone the system's menu follows the text size and is what people expect, so it is used there:
/// a popover would fill an iPhone's screen.
struct PopoverMenu<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder let content: Content

    @State private var isOpen = false

    var body: some View {
        #if os(iOS)
            Menu {
                content
            } label: {
                Label(title, systemImage: systemImage)
            }
        #else
            popover
        #endif
    }

    private var popover: some View {
        Button {
            isOpen = true
        } label: {
            Label(title, systemImage: systemImage)
        }
        .popover(isPresented: $isOpen) {
            ScaledVStack(alignment: .leading, spacing: 2) { content }
                .buttonStyle(MenuRowButtonStyle())
                .environment(\.closeMenu, { isOpen = false })
                .scaledPadding(8)
                .scaledFrame(minWidth: 220)
        }
    }
}

/// A button as a row of a `PopoverMenu`.
private struct MenuRowButtonStyle: PrimitiveButtonStyle {
    @Environment(\.closeMenu) private var closeMenu

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.trigger()
            closeMenu()
        } label: {
            configuration.label
                .scaledFont(.body)
                .foregroundStyle(configuration.role == .destructive ? ThemeStyle.danger : ThemeStyle.primaryText)
                .frame(maxWidth: .infinity, alignment: .leading)
                .scaledPadding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
