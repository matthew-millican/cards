import SwiftUI

/// A row of options with one selected, like a segmented picker. The system's segmented control keeps its small
/// text on the Mac whatever the text size, so this draws its own.
struct SegmentedChoice<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [Value]
    let title: (Value) -> String

    private static var corner: CGFloat { 8 }

    var body: some View {
        ScaledHStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    selection = option
                } label: {
                    Text(title(option))
                        .scaledFont(.body)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .scaledPadding(.vertical, 4)
                        .scaledPadding(.horizontal, 8)
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(isSelected ? ThemeStyle.onAccent : ThemeStyle.primaryText)
                        .background {
                            if isSelected { RoundedRectangle(cornerRadius: 6).fill(.accentFill) }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .scaledPadding(2)
        .background(.chip, in: RoundedRectangle(cornerRadius: Self.corner))
        .accessibilityElement(children: .contain)
    }
}
