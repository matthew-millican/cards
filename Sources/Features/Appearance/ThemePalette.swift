/// How much contrast the palette gives. The standard targets are WCAG AA; the increased ones are used when the user
/// turns on Increase Contrast in the system's accessibility settings.
struct ContrastTargets: Equatable, Sendable {
    /// Ordinary text, such as secondary labels.
    let text: Double
    /// The main text.
    let mainText: Double
    /// Icons, fills and the edges of controls.
    let graphic: Double

    static let standard = ContrastTargets(text: 4.5, mainText: 7, graphic: 3)
    static let increased = ContrastTargets(text: 7, mainText: 10, graphic: 4.5)
}

/// Every colour the app draws with, for one theme. Each is worked out from the theme's four chosen colours, and
/// nudged only as far as needed to keep text and icons readable.
struct ThemePalette: Equatable, Sendable {
    /// The window, the sidebar and the background of sheets.
    let background: RGB
    /// Panels, form rows and fields, a step away from the background.
    let surface: RGB
    let primaryText: RGB
    /// Readable on the background, a panel and a chip.
    let secondaryText: RGB
    /// The accent as a fill (selection, buttons, bars and chart lines), clear against the background, a panel and a
    /// chip, so a selected segment stands out from the rest of its control.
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
    /// Gentle lines, such as chart gridlines, that only decorate.
    let divider: RGB
    /// The edges of fields and buttons, clear enough against the background and a panel to find the control.
    let outline: RGB
    /// Calendar days with more and more reviews. Even the first stands out from an empty day (`chip`).
    let activityLevels: [RGB]
    /// Whether the background is dark, so the system's own controls can be drawn to match.
    let isDark: Bool

    /// - Parameters:
    ///   - background, text, accent, highlight: the theme's chosen colours in their roles.
    ///   - isDark: whether panels and tints move towards white (dark themes) or towards black (light themes).
    init(
        background: RGB, text: RGB, accent: RGB, highlight: RGB, isDark: Bool,
        targets: ContrastTargets = .standard
    ) {
        let panelTowards = isDark ? RGB.white : RGB.black
        self.background = background
        self.isDark = isDark
        let surface = background.mixed(with: panelTowards, amount: isDark ? 0.07 : 0.04)
        self.surface = surface
        let both = [background, surface]

        let primary = text.adjusted(toContrast: targets.mainText, against: both)
        primaryText = primary
        let chip = surface.mixed(with: primary, amount: isDark ? 0.14 : 0.09)
        self.chip = chip
        secondaryText = primary.mixed(with: background, amount: 0.3)
            .adjusted(toContrast: targets.text, against: both + [chip])
        divider = background.mixed(with: primary, amount: 0.2)
        outline = background.mixed(with: primary, amount: 0.2).adjusted(toContrast: targets.graphic, against: both)

        let fill = accent.adjusted(toContrast: targets.graphic, against: both + [chip])
        accentFill = fill
        onAccent =
            [background, RGB.black, RGB.white].max { $0.contrast(with: fill) < $1.contrast(with: fill) } ?? .white
        accentText = accent.adjusted(toContrast: targets.text, against: both)
        self.highlight = highlight.adjusted(toContrast: targets.text, against: both)
        // Each level is a step further from an empty day, starting from a blend of the accent and the empty day.
        let quietest = chip.mixed(with: fill, amount: 0.5)
        activityLevels = [0, 1, 2, 3].map { step in
            quietest.adjusted(toContrast: targets.graphic + Double(step) * 1.5, against: [chip])
        }

        // Meanings keep their usual hues, tuned for this theme's background.
        success = RGB(red: 0.20, green: 0.72, blue: 0.35).adjusted(toContrast: targets.text, against: both)
        warning = RGB(red: 0.93, green: 0.62, blue: 0.10).adjusted(toContrast: targets.text, against: both)
        danger = RGB(red: 0.90, green: 0.22, blue: 0.20).adjusted(toContrast: targets.text, against: both)
        successFill = Self.gentleFill(of: success, on: surface, text: primary, contrast: targets.text)
        dangerFill = Self.gentleFill(of: danger, on: surface, text: primary, contrast: targets.text)
    }

    /// A background tinted with `colour`, as strong as it can be while `text` stays readable on it.
    private static func gentleFill(of colour: RGB, on surface: RGB, text: RGB, contrast: Double) -> RGB {
        var amount = 0.3
        while amount > 0, text.contrast(with: surface.mixed(with: colour, amount: amount)) < contrast {
            amount -= 0.02
        }
        return surface.mixed(with: colour, amount: max(amount, 0))
    }
}
