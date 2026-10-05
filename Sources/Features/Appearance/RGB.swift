import SwiftUI

/// A colour in sRGB, with the maths needed to check and fix contrast.
struct RGB: Equatable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    static let white = RGB(red: 1, green: 1, blue: 1)
    static let black = RGB(red: 0, green: 0, blue: 0)

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// From a hex string such as `#D786B9` or `D786B9`. Nil if it is not six hex digits.
    init?(hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard digits.count == 6, let value = Int(digits, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255)
    }

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }

    /// How bright the colour looks, from 0 (black) to 1 (white), as defined for WCAG contrast.
    var luminance: Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// The WCAG contrast ratio with another colour, from 1 (identical) to 21 (black on white).
    func contrast(with other: RGB) -> Double {
        let lighter = max(luminance, other.luminance)
        let darker = min(luminance, other.luminance)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// A blend towards `other`: 0 gives this colour and 1 gives `other`.
    func mixed(with other: RGB, amount: Double) -> RGB {
        RGB(
            red: red + (other.red - red) * amount, green: green + (other.green - green) * amount,
            blue: blue + (other.blue - blue) * amount)
    }

    /// This colour, made lighter or darker, only as far as needed to reach `minimum` contrast with every one of
    /// `backgrounds`. It moves towards white or black, whichever gives the backgrounds more contrast, so its hue is
    /// kept. A colour that already has enough contrast is returned unchanged.
    func adjusted(toContrast minimum: Double, against backgrounds: [RGB]) -> RGB {
        func worst(_ colour: RGB) -> Double { backgrounds.map(colour.contrast(with:)).min() ?? 21 }
        guard worst(self) < minimum else { return self }
        let towardsWhite =
            backgrounds.map { RGB.white.contrast(with: $0) }.reduce(0, +)
            >= backgrounds.map { RGB.black.contrast(with: $0) }.reduce(0, +)
        let target = towardsWhite ? RGB.white : RGB.black
        var amount = 0.0
        while amount < 1, worst(mixed(with: target, amount: amount)) < minimum { amount += 0.01 }
        return mixed(with: target, amount: min(amount, 1))
    }
}
