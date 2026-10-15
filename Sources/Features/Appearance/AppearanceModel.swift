public import Foundation
public import Observation
public import SwiftUI

extension EnvironmentValues {
    /// How much to scale text and the sizes that depend on it, from the user's text size. 1 is standard.
    @Entry var textScale: CGFloat = 1
    /// How much to scale gaps and padding: they grow with the text, but more gently, so layouts do not balloon.
    @Entry var spacingScale: CGFloat = 1
    /// The user's text size, for a sheet to set again (see `themedSheet`).
    @Entry var textSize = TextSize.standard
}

/// The user's choices about how the app looks, remembered between launches. Kept on this device.
@MainActor
@Observable
public final class AppearanceModel {
    /// The theme the user picked, or nil to follow the device: Light when it is in light mode, Dark when dark.
    public var theme: Theme? {
        didSet { defaults.set(theme?.id, forKey: Self.themeKey) }
    }

    public var textSize: TextSize {
        didSet { defaults.set(textSize.rawValue, forKey: Self.textSizeKey) }
    }

    /// Whether the Mac itself is in dark mode. It is read from the system, not from the window, because the window's
    /// own appearance is changed to match the theme and would then report the theme back.
    public private(set) var systemIsDark: Bool

    private static let textSizeKey = "appearance.textSize"
    private static let themeKey = "appearance.theme"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults, systemIsDark: Bool? = nil) {
        self.defaults = defaults
        self.systemIsDark = systemIsDark ?? Self.currentSystemIsDark()
        textSize = defaults.object(forKey: Self.textSizeKey).flatMap { $0 as? Int }.flatMap(TextSize.init) ?? .standard
        theme = defaults.string(forKey: Self.themeKey).flatMap { id in Theme.all.first { $0.id == id } }
        #if os(macOS)
            DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.systemIsDark = Self.currentSystemIsDark() }
            }
        #endif
    }

    private static func currentSystemIsDark() -> Bool {
        #if os(macOS)
            NSApplication.shared.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        #else
            false
        #endif
    }

    /// The theme to draw with: the one picked, or Light or Dark to match the device. On the iPad the device's mode is
    /// the one the view is shown in, passed as `deviceScheme`.
    func effectiveTheme(deviceScheme: ColorScheme) -> Theme {
        #if os(macOS)
            theme ?? (systemIsDark ? .dark : .light)
        #else
            theme ?? (deviceScheme == .dark ? .dark : .light)
        #endif
    }

    public var canGrow: Bool { textSize != TextSize.allCases.last }
    public var canShrink: Bool { textSize != TextSize.allCases.first }

    public func grow() {
        if let bigger = TextSize(rawValue: textSize.rawValue + 1) { textSize = bigger }
    }

    public func shrink() {
        if let smaller = TextSize(rawValue: textSize.rawValue - 1) { textSize = smaller }
    }
}

extension View {
    /// Shows this view, and everything in it, in the user's chosen theme and at their chosen text size.
    public func styled(by appearance: AppearanceModel) -> some View {
        modifier(Styling(appearance: appearance))
    }
}

private struct Styling: ViewModifier {
    let appearance: AppearanceModel
    @Environment(\.colorScheme) private var deviceScheme
    @Environment(\.colorSchemeContrast) private var systemContrast

    func body(content: Content) -> some View {
        let theme = appearance.effectiveTheme(deviceScheme: deviceScheme)
        let palette = systemContrast == .increased ? theme.increasedContrastPalette : theme.palette
        content
            .modifier(TextSizing(textSize: appearance.textSize))
            .environment(\.palette, palette)
            .tint(palette.accentFill.color)
            .foregroundStyle(.primaryText)
            #if os(iOS)
                // iOS draws a plain button as text in the accent colour, which the text colour above would override.
                .buttonStyle(AccentTextButtonStyle())
            #endif
            .scrollContentBackground(.hidden)
            // Drawn outside the themed area, so it takes the colour itself.
            .background(palette.background.color)
            #if os(macOS)
                .containerBackground(palette.background.color, for: .window)
                .toolbarBackground(palette.background.color, for: .windowToolbar)
            #endif
            // The system's own controls are drawn light or dark to match the theme in use.
            .preferredColorScheme(theme.isDark ? .dark : .light)
    }
}

private struct TextSizing: ViewModifier {
    /// The share of the text's growth that gaps and padding follow.
    static let spacingGrowth: CGFloat = 0.6

    let textSize: TextSize

    func body(content: Content) -> some View {
        content
            .environment(\.textSize, textSize)
            .environment(\.textScale, textSize.scale)
            .environment(\.spacingScale, 1 + (textSize.scale - 1) * TextSizing.spacingGrowth)
            .dynamicTypeSize(textSize.dynamicTypeSize)
            .controlSize(textSize.controlSize)
            #if os(macOS)
                .font(.system(size: ScaledFont.macOSSize(for: .body) * textSize.scale))
                .buttonStyle(ScaledButtonStyle())
            #endif
    }
}

/// Text in one of the standard styles, at the user's text size. The Mac has no Dynamic Type, so there the size is
/// worked out here; on the iPad the system scales the style.
private struct ScaledFont: ViewModifier {
    let style: Font.TextStyle
    let weight: Font.Weight?
    @Environment(\.textScale) private var scale

    func body(content: Content) -> some View {
        #if os(macOS)
            content.font(
                .system(size: Self.macOSSize(for: style) * scale, weight: weight ?? Self.macOSWeight(for: style)))
        #else
            content.font(.system(style, weight: weight))
        #endif
    }

    /// The point sizes macOS gives each text style.
    static func macOSSize(for style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 26
        case .title: 22
        case .title2: 17
        case .title3: 15
        case .headline, .body: 13
        case .callout: 12
        case .subheadline: 11
        default: 10
        }
    }

    private static func macOSWeight(for style: Font.TextStyle) -> Font.Weight {
        style == .headline ? .bold : .regular
    }
}

#if os(macOS)
    /// The Mac's standard buttons, with their label at the user's text size. A button ignores the font set around it,
    /// so the label's font is set here.
    struct ScaledButtonStyle: PrimitiveButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            Button(role: configuration.role, action: configuration.trigger) {
                configuration.label.scaledFont(.body)
            }
            .buttonStyle(.bordered)
        }
    }
#endif

extension View {
    /// Like `.font(style)`, but follows the user's text size on the Mac as well.
    func scaledFont(_ style: Font.TextStyle, weight: Font.Weight? = nil) -> some View {
        modifier(ScaledFont(style: style, weight: weight))
    }

    /// The size of a sheet on the Mac. The width grows with the text size, but the height does not: the contents
    /// scroll, and a sheet taller than its window would be cut off at the bottom.
    func sheetSized(minWidth: CGFloat, idealWidth: CGFloat? = nil, idealHeight: CGFloat = 560) -> some View {
        scaledFrame(minWidth: minWidth, idealWidth: idealWidth).frame(minHeight: 420, idealHeight: idealHeight)
    }

    /// A width limit or window size that grows with the text size, so more text still fits.
    func scaledFrame(
        minWidth: CGFloat? = nil, idealWidth: CGFloat? = nil, maxWidth: CGFloat? = nil, minHeight: CGFloat? = nil,
        idealHeight: CGFloat? = nil, maxHeight: CGFloat? = nil
    ) -> some View {
        modifier(
            ScaledFrame(
                minWidth: minWidth, idealWidth: idealWidth, maxWidth: maxWidth, minHeight: minHeight,
                idealHeight: idealHeight, maxHeight: maxHeight))
    }
}

private struct ScaledFrame: ViewModifier {
    let minWidth: CGFloat?
    let idealWidth: CGFloat?
    let maxWidth: CGFloat?
    let minHeight: CGFloat?
    let idealHeight: CGFloat?
    let maxHeight: CGFloat?
    @Environment(\.textScale) private var scale

    func body(content: Content) -> some View {
        content.frame(
            minWidth: minWidth.map { $0 * scale }, idealWidth: idealWidth.map { $0 * scale },
            maxWidth: maxWidth.map { $0 * scale }, minHeight: minHeight.map { $0 * scale },
            idealHeight: idealHeight.map { $0 * scale }, maxHeight: maxHeight.map { $0 * scale })
    }
}
