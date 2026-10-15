import Domain
public import SwiftUI

public struct RecentlyDeletedView: View {
    @State private var model: RecentlyDeletedViewModel
    @State private var pendingPermanentDelete: Deck?
    @State private var isConfirmingDeleteAll = false
    private let changes: ChangeTracker

    public init(environment: AppEnvironment, changes: ChangeTracker) {
        self.changes = changes
        _model = State(
            initialValue: RecentlyDeletedViewModel(
                decks: environment.decks, changes: changes, clock: environment.clock))
    }

    public var body: some View {
        NavigationStack {
            Group {
                if model.rows.isEmpty {
                    EmptyState(
                        "Nothing here", systemImage: "trash",
                        description:
                            "Deleted decks stay here for \(Deck.retentionDays) days before they are removed for good."
                    )
                } else {
                    List(model.rows) { row in
                        HStack {
                            ScaledVStack(alignment: .leading, spacing: 2) {
                                Text(row.deck.title).scaledFont(.headline)
                                Text("\(row.daysRemaining.counted("day")) left")
                                    .scaledFont(.caption).foregroundStyle(.secondaryText)
                            }
                            Spacer()
                            Button("Restore") { Task { await model.restore(row.deck) } }
                                .buttonStyle(.bordered)
                            Button("Delete Now", role: .destructive) { pendingPermanentDelete = row.deck }
                                .buttonStyle(.bordered)
                        }
                        .accessibilityElement(children: .contain)
                    }
                }
            }
            .background(.pageBackground)
            .themedToolbar()
            .sheetTitle("Recently Deleted")
            .task(id: changes.revision) { await model.load() }
            .confirmationDialog(
                "Delete permanently?", isPresented: $pendingPermanentDelete.isPresent(), titleVisibility: .visible,
                presenting: pendingPermanentDelete
            ) { deck in
                Button("Delete “\(deck.title)” Permanently", role: .destructive) {
                    Task { await model.deletePermanently(deck) }
                }
            } message: { _ in
                Text("The deck and all its cards will be removed. This cannot be undone.")
            }
            .confirmationDialog(
                "Permanently delete \(model.rows.count.counted("deck")) and their cards?",
                isPresented: $isConfirmingDeleteAll, titleVisibility: .visible
            ) {
                Button("Delete All", role: .destructive) { Task { await model.deleteAll() } }
            } message: {
                Text("This cannot be undone.")
            }
            .errorAlert($model.errorMessage)
        }
        .sheetActions {
            if !model.rows.isEmpty {
                Button("Delete All", role: .destructive) { isConfirmingDeleteAll = true }
                    .accessibilityIdentifier("deleteAllButton")
            }
            SheetDoneButton()
        }
        #if os(macOS)
            .sheetSized(minWidth: 480)
        #endif
    }
}
