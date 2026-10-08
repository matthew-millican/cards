import SwiftUI

/// iOS's own look for a button: its title in the accent colour. Used on the iPad and iPhone for every button
/// without a style of its own, since the app's text colour would otherwise make buttons look like any other text.
struct AccentTextButtonStyle: ButtonStyle {
    private static let pressedOpacity = 0.5
    private static let disabledOpacity = 0.4

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.accentText)
            .opacity(isEnabled ? (configuration.isPressed ? Self.pressedOpacity : 1) : Self.disabledOpacity)
            .contentShape(Rectangle())
    }
}
