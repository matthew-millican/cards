import Foundation
import SwiftUI
import Testing

@testable import Features

@MainActor
@Suite("Appearance")
struct AppearanceModelTests {
    @Test("text starts at the standard size")
    func standardByDefault() {
        let appearance = AppearanceModel(defaults: Harness.freshDefaults())
        #expect(appearance.textSize == .standard)
        #expect(TextSize.standard.scale == 1)
        #expect(TextSize.standard.dynamicTypeSize == .large)
    }

    @Test("each step is larger than the one before")
    func stepsGrow() {
        let scales = TextSize.allCases.map(\.scale)
        #expect(scales == scales.sorted())
        #expect(Set(scales).count == scales.count)
        #expect(TextSize.largest.percent == "175%")
    }

    @Test("growing and shrinking stop at the ends")
    func bounds() {
        let appearance = AppearanceModel(defaults: Harness.freshDefaults())
        for _ in 0..<20 { appearance.grow() }
        #expect(appearance.textSize == .largest)
        #expect(!appearance.canGrow && appearance.canShrink)
        for _ in 0..<20 { appearance.shrink() }
        #expect(appearance.textSize == .extraSmall)
        #expect(appearance.canGrow && !appearance.canShrink)
    }

    @Test("the chosen size is remembered, and an unknown saved value falls back to standard")
    func remembered() {
        let defaults = Harness.freshDefaults()
        let appearance = AppearanceModel(defaults: defaults)
        appearance.grow()
        appearance.grow()
        #expect(AppearanceModel(defaults: defaults).textSize == .extraLarge)

        defaults.set(99, forKey: "appearance.textSize")
        #expect(AppearanceModel(defaults: defaults).textSize == .standard)
        defaults.set("big", forKey: "appearance.textSize")
        #expect(AppearanceModel(defaults: defaults).textSize == .standard)
    }
}
