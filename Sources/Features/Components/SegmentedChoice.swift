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
                        .scaledPadding(.vertical, 4)
                        .scaledPadding(.horizontal, 8)
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .background(isSelected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .scaledPadding(2)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: Self.corner))
        .accessibilityElement(children: .contain)
    }
}
