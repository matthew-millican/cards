import SwiftUI

/// The main action on a screen: the accent colour, with its title in the colour made to be read on it. The system's
/// prominent and default buttons always use white titles, which cannot be read on a light accent.
struct ProminentButtonStyle: ButtonStyle {
    private static let corner: CGFloat = 6
    private static let pressedOpacity = 0.8
    private static let disabledOpacity = 0.4

    /// True for a button as wide as the space it is in, and taller, such as the one way on from a phone's screen.
    var fillsWidth = false

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(.body, weight: .semibold)
            // A main button's title stays on one line: a row that cannot fit it puts the button on a line of its own.
            .fixedSize()
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .foregroundStyle(.onAccent)
            .scaledPadding(.horizontal, 12)
            .scaledPadding(.vertical, fillsWidth ? 12 : 5)
            .background(.accentFill, in: RoundedRectangle(cornerRadius: Self.corner))
            .contentShape(RoundedRectangle(cornerRadius: Self.corner))
            .opacity(isEnabled ? (configuration.isPressed ? Self.pressedOpacity : 1) : Self.disabledOpacity)
    }
}

extension ButtonStyle where Self == ProminentButtonStyle {
    static var prominent: ProminentButtonStyle { ProminentButtonStyle() }
    static var prominentFullWidth: ProminentButtonStyle { ProminentButtonStyle(fillsWidth: true) }
}
