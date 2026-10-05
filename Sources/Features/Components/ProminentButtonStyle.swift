import SwiftUI

/// The main action on a screen: the accent colour, with its title in the colour made to be read on it. The system's
/// prominent and default buttons always use white titles, which cannot be read on a light accent.
struct ProminentButtonStyle: ButtonStyle {
    private static let corner: CGFloat = 6
    private static let pressedOpacity = 0.8
    private static let disabledOpacity = 0.4

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(.body, weight: .semibold)
            .foregroundStyle(.onAccent)
            .scaledPadding(.horizontal, 12)
            .scaledPadding(.vertical, 5)
            .background(.accentFill, in: RoundedRectangle(cornerRadius: Self.corner))
            .contentShape(RoundedRectangle(cornerRadius: Self.corner))
            .opacity(isEnabled ? (configuration.isPressed ? Self.pressedOpacity : 1) : Self.disabledOpacity)
    }
}

extension ButtonStyle where Self == ProminentButtonStyle {
    static var prominent: ProminentButtonStyle { ProminentButtonStyle() }
}
