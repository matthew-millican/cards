import SwiftUI

/// One choice in the theme picker: the theme's four colours, its name, and a tick if it is in use.
struct ThemeRow: View {
    let name: String
    /// Hex codes of the theme's four colours. Empty for "Match this device".
    let swatches: [String]
    let isSelected: Bool
    let action: () -> Void

    private static let swatchSize: CGFloat = 18
    private static let swatchOverlap: CGFloat = 4
    /// The width of four overlapping swatches, so "Match this device" lines up with the names below it.
    private static let swatchRowWidth = swatchSize * 4 - swatchOverlap * 3

    var body: some View {
        Button(action: action) {
            ScaledHStack(spacing: 10) {
                swatchRow
                Text(name)
                Spacer(minLength: 0)
                if isSelected { Image(systemName: "checkmark").foregroundStyle(.accentText) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var swatchRow: some View {
        if swatches.isEmpty {
            Image(systemName: "circle.lefthalf.filled").scaledFont(.title3).foregroundStyle(.secondaryText)
                .scaledFrame(minWidth: Self.swatchRowWidth, maxWidth: Self.swatchRowWidth)
        } else {
            ScaledHStack(spacing: -Self.swatchOverlap) {
                ForEach(swatches.indices, id: \.self) { index in
                    Circle()
                        .fill(RGB(hex: swatches[index])?.color ?? .clear)
                        .scaledFrame(minWidth: Self.swatchSize, maxWidth: Self.swatchSize, minHeight: Self.swatchSize)
                        .overlay(Circle().strokeBorder(.outline))
                }
            }
            .accessibilityHidden(true)
        }
    }
}
