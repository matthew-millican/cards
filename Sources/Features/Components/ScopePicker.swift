import Domain
import SwiftUI

/// Chooses between all active decks, one deck, or every deck with a tag.
struct ScopePicker: View {
    @Binding var scope: StudyScope
    let decks: [Deck]

    private var tags: [String] { Set(decks.flatMap(\.tags)).sorted() }

    private var groups: [PickerGroup<StudyScope>] {
        var groups = [PickerGroup<StudyScope>(options: [PickerOption(value: .allDecks, title: "All active decks")])]
        if !decks.isEmpty {
            groups.append(
                PickerGroup(
                    heading: "Deck",
                    options: decks.map { PickerOption<StudyScope>(value: .deck($0.id), title: $0.title) }))
        }
        if !tags.isEmpty {
            groups.append(
                PickerGroup(
                    heading: "Tag", options: tags.map { PickerOption<StudyScope>(value: .tag($0), title: "#\($0)") }))
        }
        return groups
    }

    var body: some View {
        MenuPicker(title: "Decks", selection: $scope, groups: groups)
    }
}
