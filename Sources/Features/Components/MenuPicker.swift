import SwiftUI

/// One choice in a `MenuPicker`.
struct PickerOption<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var id: String { title }
}

/// Choices under an optional heading.
struct PickerGroup<Value: Hashable>: Identifiable {
    var heading: String?
    var options: [PickerOption<Value>]
    var id: String { heading ?? "" }
}

/// A title with a button that shows the current choice and opens a list of the others. The system's pop-up button
/// and menus keep their small text on the Mac whatever the text size, so this draws its own.
struct MenuPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let groups: [PickerGroup<Value>]

    @State private var isOpen = false

    init(title: String, selection: Binding<Value>, options: [PickerOption<Value>]) {
        self.init(title: title, selection: selection, groups: [PickerGroup(options: options)])
    }

    init(title: String, selection: Binding<Value>, groups: [PickerGroup<Value>]) {
        self.title = title
        _selection = selection
        self.groups = groups
    }

    private var current: String {
        groups.flatMap(\.options).first { $0.value == selection }?.title ?? ""
    }

    var body: some View {
        LabeledContent(title) {
            Button {
                isOpen = true
            } label: {
                ScaledHStack(spacing: 6) {
                    Text(current)
                    Image(systemName: "chevron.up.chevron.down").imageScale(.small).accessibilityHidden(true)
                }
            }
            .accessibilityHint("Opens a list of choices")
            .popover(isPresented: $isOpen) { choices }
        }
    }

    private var choices: some View {
        ScrollView {
            ScaledVStack(alignment: .leading, spacing: 4) {
                ForEach(groups) { group in
                    if let heading = group.heading {
                        Text(heading).scaledFont(.subheadline, weight: .semibold).foregroundStyle(.secondaryText)
                    }
                    ForEach(group.options) { option in
                        Button {
                            selection = option.value
                            isOpen = false
                        } label: {
                            Label(option.title, systemImage: option.value == selection ? "checkmark" : "")
                                .labelStyle(ChoiceLabelStyle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding()
        }
        .scaledFont(.body)
        .scaledFrame(minWidth: 220, maxHeight: 360)
    }
}

/// A choice's title with a space for the tick, so the titles line up whether or not one is ticked.
private struct ChoiceLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.icon.frame(width: 20)
            configuration.title
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}
