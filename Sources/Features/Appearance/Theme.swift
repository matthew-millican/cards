/// A colour theme: a name, four chosen colours, and the roles they play. Themes are data. To add one, add an entry
/// to `definitions`; every other colour is worked out from these four.
public struct Theme: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    /// Whether the theme has a dark background, so the system draws its own controls to match.
    public let isDark: Bool
    /// The four colours as chosen, as hex codes, for the swatch in the picker.
    public let swatches: [String]
    let palette: ThemePalette
    /// The colours to use when the user has turned on Increase Contrast.
    let increasedContrastPalette: ThemePalette

    /// Where a role's colour comes from: one of the four chosen colours, or one of them mixed towards another.
    private enum Source {
        case swatch(Int)
        case tinted(Int, towards: RGB, amount: Double)
    }

    private struct Definition {
        let id: String
        let name: String
        let isDark: Bool
        let swatches: [String]
        let background: Source
        let text: Source
        let accent: Source
        let highlight: Source
    }

    private init(_ definition: Definition) {
        let colours = definition.swatches.compactMap(RGB.init(hex:))
        func resolve(_ source: Source) -> RGB {
            switch source {
            case .swatch(let index): colours[index]
            case .tinted(let index, let target, let amount): colours[index].mixed(with: target, amount: amount)
            }
        }
        id = definition.id
        name = definition.name
        isDark = definition.isDark
        swatches = definition.swatches
        func makePalette(_ targets: ContrastTargets) -> ThemePalette {
            ThemePalette(
                background: resolve(definition.background), text: resolve(definition.text),
                accent: resolve(definition.accent), highlight: resolve(definition.highlight), isDark: definition.isDark,
                targets: targets)
        }
        palette = makePalette(.standard)
        increasedContrastPalette = makePalette(.increased)
    }

    private static let definitions = [
        // Background, text, accent, highlight.
        Definition(
            id: "light", name: "Light", isDark: false, swatches: ["#FBFBFA", "#1D1D1F", "#0B5FD0", "#B45309"],
            background: .swatch(0), text: .swatch(1), accent: .swatch(2), highlight: .swatch(3)),
        Definition(
            id: "dark", name: "Dark", isDark: true, swatches: ["#1B1C1F", "#F2F2F3", "#6EA8FF", "#F0B050"],
            background: .swatch(0), text: .swatch(1), accent: .swatch(2), highlight: .swatch(3)),
        Definition(
            id: "rosewood", name: "Rosewood", isDark: true, swatches: ["#D786B9", "#DB8332", "#ECB86A", "#581F38"],
            background: .swatch(3), text: .swatch(2), accent: .swatch(0), highlight: .swatch(1)),
        // This palette has no light colour, so its text is the slate blue mixed towards white. The slate looked
        // greyed out as a highlight, so the highlight is the red, lightened to stand apart from the accent.
        Definition(
            id: "harbour", name: "Harbour", isDark: true, swatches: ["#AA3134", "#4D5673", "#222D45", "#AA3134"],
            background: .swatch(2), text: .tinted(1, towards: .white, amount: 0.85), accent: .swatch(0),
            highlight: .tinted(0, towards: .white, amount: 0.45)),
        // A light theme: the aqua is mixed towards white for the background.
        Definition(
            id: "lagoon", name: "Lagoon", isDark: false, swatches: ["#5BB1B8", "#B5C871", "#367786", "#96E889"],
            background: .tinted(0, towards: .white, amount: 0.88), text: .swatch(2), accent: .swatch(0),
            highlight: .swatch(1)),
        // The olive is darkened for the background, so the meaning colours can stay vivid against it.
        Definition(
            id: "olive-grove", name: "Olive Grove", isDark: true,
            swatches: ["#524C14", "#C5BD54", "#D25F28", "#ED774D"],
            background: .tinted(0, towards: .black, amount: 0.35), text: .swatch(1), accent: .swatch(3),
            highlight: .swatch(2)),
    ]

    /// Every theme, from the lightest background to the darkest.
    public static let all = definitions.map(Theme.init).sorted {
        $0.palette.background.luminance > $1.palette.background.luminance
    }

    public static let light = all.first { $0.id == "light" } ?? all[0]
    public static let dark = all.first { $0.id == "dark" } ?? all[0]
}
