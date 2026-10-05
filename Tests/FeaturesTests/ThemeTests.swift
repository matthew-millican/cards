import SwiftUI
import Testing

@testable import Features

@Suite("Colour maths")
struct ColourMathTests {
    @Test("hex codes are read with or without the hash, and bad ones are refused")
    func hex() throws {
        let colour = try #require(RGB(hex: "#D786B9"))
        #expect(abs(colour.red - 215.0 / 255) < 1e-9)
        #expect(RGB(hex: "D786B9") == colour)
        #expect(RGB(hex: "3ED774D") == nil)
        #expect(RGB(hex: "#12345") == nil)
        #expect(RGB(hex: "#GGGGGG") == nil)
    }

    @Test("black on white is the greatest contrast, and a colour against itself the least")
    func contrastLimits() {
        #expect(abs(RGB.black.contrast(with: .white) - 21) < 1e-9)
        #expect(RGB.white.contrast(with: .black) == RGB.black.contrast(with: .white))
        #expect(RGB.white.contrast(with: .white) == 1)
    }

    @Test("mixing goes from one colour to the other")
    func mixing() {
        #expect(RGB.black.mixed(with: .white, amount: 0) == .black)
        #expect(RGB.black.mixed(with: .white, amount: 1) == .white)
        #expect(abs(RGB.black.mixed(with: .white, amount: 0.5).red - 0.5) < 1e-9)
    }

    @Test("a colour is only changed as much as needed, towards the end that gives more contrast")
    func adjusting() throws {
        let readable = RGB.black
        #expect(readable.adjusted(toContrast: 4.5, against: [.white]) == readable)

        let grey = try #require(RGB(hex: "#808080"))
        let onDark = grey.adjusted(toContrast: 7, against: [.black])
        #expect(onDark.luminance > grey.luminance)
        #expect(onDark.contrast(with: .black) >= 7)

        let onLight = grey.adjusted(toContrast: 7, against: [.white])
        #expect(onLight.luminance < grey.luminance)
        #expect(onLight.contrast(with: .white) >= 7)
    }
}

@Suite("Themes")
struct ThemeTests {
    @Test("there are the two built-in themes and four colourful ones, each with four valid colours")
    func themes() {
        #expect(Theme.all.count == 6)
        #expect(Set(Theme.all.map(\.id)).count == 6)
        for theme in Theme.all {
            #expect(theme.swatches.count == 4, "\(theme.name)")
            #expect(theme.swatches.allSatisfy { RGB(hex: $0) != nil }, "\(theme.name)")
        }
    }

    @Test("they run from the lightest background to the darkest, with Light first and Dark last")
    func order() {
        let luminances = Theme.all.map(\.palette.background.luminance)
        #expect(luminances == luminances.sorted(by: >))
        #expect(Theme.all.first == .light)
        #expect(Theme.all.last == .dark)
        #expect(!Theme.light.isDark && Theme.dark.isDark)
    }

    @Test("every theme keeps text, icons and fills readable (WCAG AA)", arguments: Theme.all)
    func contrast(theme: Theme) {
        let palette = theme.palette
        let name = theme.name
        func check(_ colour: RGB, on background: RGB, atLeast minimum: Double, _ what: String) {
            let ratio = colour.contrast(with: background)
            #expect(ratio >= minimum, "\(name): \(what) is \(ratio):1, needs \(minimum):1")
        }
        for ground in [palette.background, palette.surface] {
            check(palette.primaryText, on: ground, atLeast: 7, "main text")
            for (what, colour) in [
                ("secondary text", palette.secondaryText), ("accent as text", palette.accentText),
                ("highlight", palette.highlight), ("success", palette.success), ("warning", palette.warning),
                ("danger", palette.danger),
            ] {
                check(colour, on: ground, atLeast: 4.5, what)
            }
            check(palette.accentFill, on: ground, atLeast: 3, "accent fill")
        }
        check(palette.onAccent, on: palette.accentFill, atLeast: 4.5, "text on the accent")
        check(palette.primaryText, on: palette.chip, atLeast: 4.5, "text on a tag")
        check(palette.primaryText, on: palette.successFill, atLeast: 4.5, "text on a right answer")
        check(palette.primaryText, on: palette.dangerFill, atLeast: 4.5, "text on a wrong answer")
        check(palette.divider, on: palette.background, atLeast: 1.3, "divider")
        check(palette.chip, on: palette.surface, atLeast: 1.1, "tag against a panel")
        check(palette.secondaryText, on: palette.chip, atLeast: 4.5, "secondary text on a chip")
        check(palette.accentFill, on: palette.chip, atLeast: 3, "a selected segment against its control")
        for ground in [palette.background, palette.surface] {
            check(palette.outline, on: ground, atLeast: 3, "the edge of a field")
        }
        for (index, level) in palette.activityLevels.enumerated() {
            check(level, on: palette.chip, atLeast: 3, "calendar shade \(index + 1) against an empty day")
        }
        let strengths = palette.activityLevels.map { $0.contrast(with: palette.chip) }
        #expect(strengths == strengths.sorted(), "\(name): calendar shades grow stronger")
    }

    @Test("with Increase Contrast, every theme reaches the higher targets", arguments: Theme.all)
    func increasedContrast(theme: Theme) {
        let palette = theme.increasedContrastPalette
        let targets = ContrastTargets.increased
        for ground in [palette.background, palette.surface] {
            #expect(palette.primaryText.contrast(with: ground) >= targets.mainText, "\(theme.name): main text")
            #expect(palette.secondaryText.contrast(with: ground) >= targets.text, "\(theme.name): secondary text")
            #expect(palette.accentFill.contrast(with: ground) >= targets.graphic, "\(theme.name): accent fill")
            #expect(palette.outline.contrast(with: ground) >= targets.graphic, "\(theme.name): field edge")
        }
    }

    @Test("the panel colour differs from the background")
    func surfaceDiffers() {
        for theme in Theme.all { #expect(theme.palette.surface != theme.palette.background, "\(theme.name)") }
    }
}

@MainActor
@Suite("Theme choice")
struct ThemeChoiceTests {
    @Test("the device decides until a theme is picked")
    func followsDevice() {
        let light = AppearanceModel(defaults: Harness.freshDefaults(), systemIsDark: false)
        let dark = AppearanceModel(defaults: Harness.freshDefaults(), systemIsDark: true)
        #expect(light.theme == nil)
        #expect(light.effectiveTheme(deviceScheme: .light) == .light)
        #expect(dark.effectiveTheme(deviceScheme: .dark) == .dark)
    }

    @Test("a picked theme overrides the device, and going back to 'match this device' follows it again")
    func pickedThenDevice() {
        let dark = AppearanceModel(defaults: Harness.freshDefaults(), systemIsDark: true)
        let light = Theme.light
        dark.theme = light
        #expect(dark.effectiveTheme(deviceScheme: .light) == light)

        dark.theme = nil
        #expect(dark.effectiveTheme(deviceScheme: .light) == .dark)
    }

    @Test("a theme's palette says whether it is dark, so sheets and controls can match")
    func paletteKnowsDarkness() {
        #expect(!Theme.light.palette.isDark)
        #expect(Theme.dark.palette.isDark)
        #expect(Theme.all.filter(\.palette.isDark).map(\.id).contains("rosewood"))
    }

    @Test("the picked theme is remembered, 'match device' is remembered, and an unknown theme falls back")
    func remembered() {
        let defaults = Harness.freshDefaults()
        let appearance = AppearanceModel(defaults: defaults)
        appearance.theme = Theme.all.first { $0.id == "lagoon" }
        #expect(AppearanceModel(defaults: defaults).theme?.id == "lagoon")

        appearance.theme = nil
        #expect(AppearanceModel(defaults: defaults).theme == nil)

        defaults.set("not-a-theme", forKey: "appearance.theme")
        #expect(AppearanceModel(defaults: defaults).theme == nil)
    }
}
