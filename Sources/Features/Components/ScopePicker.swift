import Domain
import SwiftUI

/// Chooses between all active decks, one deck, or every deck with a tag.
struct ScopePicker: View {
    @Binding var scope: StudyScope
    let decks: [Deck]

    private var tags: [String] { Set(decks.flatMap(\.tags)).sorted() }

    var body: some View {
        Picker("Decks", selection: $scope) {
            Text("All active decks").tag(StudyScope.allDecks)
            if !decks.isEmpty {
                Section("Deck") {
                    ForEach(decks) { Text($0.title).tag(StudyScope.deck($0.id)) }
                }
            }
            if !tags.isEmpty {
                Section("Tag") {
                    ForEach(tags, id: \.self) { Text("#\($0)").tag(StudyScope.tag($0)) }
                }
            }
        }
    }
}
