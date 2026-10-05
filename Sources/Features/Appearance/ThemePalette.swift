/// Every colour the app draws with, for one theme. Each is worked out from the theme's four chosen colours, and
/// nudged only as far as needed to keep text and icons readable.
struct ThemePalette: Equatable, Sendable {
    // Text needs 4.5:1 contrast (WCAG AA); the main text aims for 7:1. Icons and fills need 3:1.
    static let textContrast = 4.5
    static let mainTextContrast = 7.0
    static let graphicContrast = 3.0

    /// The window, the sidebar and the background of sheets.
    let background: RGB
    /// Panels, form rows and fields, a step away from the background.
    let surface: RGB
    let primaryText: RGB
    let secondaryText: RGB
    /// The accent as a fill (selection, buttons, bars and chart lines), clear against the background.
    let accentFill: RGB
    /// Text or an icon drawn on an `accentFill`.
    let onAccent: RGB
    /// The accent as text or an icon on the background or a panel.
    let accentText: RGB
    /// A second colour for emphasis, such as an exam countdown. It is readable as text.
    let highlight: RGB
    let success: RGB
    let warning: RGB
    let danger: RGB
    /// Gentle backgrounds for a right or a wrong answer. Primary text is readable on them.
    let successFill: RGB
    let dangerFill: RGB
    /// Tags, the unselected part of a segmented control, empty calendar days. Primary text is readable on it.
    let chip: RGB
    /// Lines between rows and around fields.
    let divider: RGB
    /// Whether the background is dark, so the system's own controls can be drawn to match.
    let isDark: Bool

    /// - Parameters:
    ///   - background, text, accent, highlight: the theme's chosen colours in their roles.
    ///   - isDark: whether panels and tints move towards white (dark themes) or towards black (light themes).
    init(background: RGB, text: RGB, accent: RGB, highlight: RGB, isDark: Bool) {
        let panelTowards = isDark ? RGB.white : RGB.black
        self.background = background
        self.isDark = isDark
        let surface = background.mixed(with: panelTowards, amount: isDark ? 0.07 : 0.04)
        self.surface = surface
        let both = [background, surface]

        let primary = text.adjusted(toContrast: Self.mainTextContrast, against: both)
        primaryText = primary
        secondaryText = primary.mixed(with: background, amount: 0.3)
            .adjusted(toContrast: Self.textContrast, against: both)
        chip = surface.mixed(with: primary, amount: isDark ? 0.14 : 0.09)
        divider = background.mixed(with: primary, amount: 0.2)

        let fill = accent.adjusted(toContrast: Self.graphicContrast, against: both)
        accentFill = fill
        onAccent =
            [background, RGB.black, RGB.white].max { $0.contrast(with: fill) < $1.contrast(with: fill) } ?? .white
        accentText = accent.adjusted(toContrast: Self.textContrast, against: both)
        self.highlight = highlight.adjusted(toContrast: Self.textContrast, against: both)

        // Meanings keep their usual hues, tuned for this theme's background.
        success = RGB(red: 0.20, green: 0.72, blue: 0.35).adjusted(toContrast: Self.textContrast, against: both)
        warning = RGB(red: 0.93, green: 0.62, blue: 0.10).adjusted(toContrast: Self.textContrast, against: both)
        danger = RGB(red: 0.90, green: 0.22, blue: 0.20).adjusted(toContrast: Self.textContrast, against: both)
        successFill = Self.gentleFill(of: success, on: surface, text: primary)
        dangerFill = Self.gentleFill(of: danger, on: surface, text: primary)
    }

    /// A background tinted with `colour`, as strong as it can be while `text` stays readable on it.
    private static func gentleFill(of colour: RGB, on surface: RGB, text: RGB) -> RGB {
        var amount = 0.3
        while amount > 0, text.contrast(with: surface.mixed(with: colour, amount: amount)) < textContrast {
            amount -= 0.02
        }
        return surface.mixed(with: colour, amount: max(amount, 0))
    }
}
