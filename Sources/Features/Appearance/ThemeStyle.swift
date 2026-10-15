import SwiftUI

extension EnvironmentValues {
    /// The colours of the theme in use.
    @Entry var palette = Theme.light.palette
}

/// A colour from the current theme, looked up when it is drawn. Use these in place of fixed colours and the system's
/// `.secondary`, so every screen follows the theme: `.foregroundStyle(.secondaryText)`.
struct ThemeStyle: ShapeStyle {
    let colour: any KeyPath<ThemePalette, RGB> & Sendable

    func resolve(in environment: EnvironmentValues) -> Color {
        environment.palette[keyPath: colour].color
    }
}

extension View {
    /// The theme's background behind a sheet, in place of the system's. A sheet does not inherit the list background
    /// setting from the window, so it is set again here.
    func themedSheet() -> some View {
        modifier(ThemedSheet())
    }
}

private struct ThemedSheet: ViewModifier {
    @Environment(\.palette) private var palette
    @Environment(\.textSize) private var textSize

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .presentationBackground(palette.background.color)
            .preferredColorScheme(palette.isDark ? .dark : .light)
            #if os(iOS)
                // A sheet does not take the button style the app's window sets (see `Styling`), nor its text size:
                // iOS gives a sheet the device's own.
                .buttonStyle(AccentTextButtonStyle())
                .dynamicTypeSize(textSize.dynamicTypeSize)
            #endif
    }
}

extension View {
    /// The theme's colour behind a navigation stack's toolbar. It has to be set inside the stack, so each sheet's own
    /// content applies it.
    func themedToolbar() -> some View {
        modifier(ThemedToolbar())
    }
}

private struct ThemedToolbar: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .toolbarBackground(palette.background.color, for: .automatic)
            .toolbarBackgroundVisibility(.visible, for: .automatic)
    }
}

extension ShapeStyle where Self == ThemeStyle {
    static var pageBackground: ThemeStyle { ThemeStyle(colour: \.background) }
    static var surface: ThemeStyle { ThemeStyle(colour: \.surface) }
    static var primaryText: ThemeStyle { ThemeStyle(colour: \.primaryText) }
    static var secondaryText: ThemeStyle { ThemeStyle(colour: \.secondaryText) }
    static var accentFill: ThemeStyle { ThemeStyle(colour: \.accentFill) }
    static var onAccent: ThemeStyle { ThemeStyle(colour: \.onAccent) }
    static var accentText: ThemeStyle { ThemeStyle(colour: \.accentText) }
    static var highlight: ThemeStyle { ThemeStyle(colour: \.highlight) }
    static var success: ThemeStyle { ThemeStyle(colour: \.success) }
    static var warning: ThemeStyle { ThemeStyle(colour: \.warning) }
    static var danger: ThemeStyle { ThemeStyle(colour: \.danger) }
    static var successFill: ThemeStyle { ThemeStyle(colour: \.successFill) }
    static var dangerFill: ThemeStyle { ThemeStyle(colour: \.dangerFill) }
    static var chip: ThemeStyle { ThemeStyle(colour: \.chip) }
    static var divider: ThemeStyle { ThemeStyle(colour: \.divider) }
    static var outline: ThemeStyle { ThemeStyle(colour: \.outline) }
}
