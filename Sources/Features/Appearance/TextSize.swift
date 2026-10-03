public import SwiftUI

/// How large text is, as the user has chosen. Standard is the system's usual size.
public enum TextSize: Int, CaseIterable, Sendable {
    case extraSmall
    case small
    case standard
    case large
    case extraLarge
    case huge
    case largest

    public var scale: CGFloat {
        switch self {
        case .extraSmall: 0.8
        case .small: 0.9
        case .standard: 1
        case .large: 1.15
        case .extraLarge: 1.3
        case .huge: 1.5
        case .largest: 1.75
        }
    }

    /// The matching system setting, which scales text on the iPad. On the Mac the system has no such setting.
    var dynamicTypeSize: DynamicTypeSize {
        switch self {
        case .extraSmall: .xSmall
        case .small: .small
        case .standard: .large
        case .large: .xLarge
        case .extraLarge: .xxLarge
        case .huge: .xxxLarge
        case .largest: .accessibility2
        }
    }

    /// How large buttons, pickers and other controls are drawn, so they keep up with the text.
    var controlSize: ControlSize {
        switch self {
        case .extraSmall: .small
        case .small, .standard, .large: .regular
        case .extraLarge, .huge: .large
        case .largest: .extraLarge
        }
    }

    public var percent: String {
        Double(scale).formatted(FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(0)))
    }
}
