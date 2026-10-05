import Domain
public import SwiftUI

public struct RecentlyDeletedView: View {
    @State private var model: RecentlyDeletedViewModel
    @State private var pendingPermanentDelete: Deck?
    @Environment(\.dismiss) private var dismiss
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
                    ContentUnavailableView(
                        "Nothing here", systemImage: "trash",
                        description: Text(
                            "Deleted decks stay here for \(Deck.retentionDays) days before they are removed for good."))
                } else {
                    List(model.rows) { row in
                        HStack {
                            ScaledVStack(alignment: .leading, spacing: 2) {
                                Text(row.deck.title).scaledFont(.headline)
                                Text(row.daysRemaining == 1 ? "1 day left" : "\(row.daysRemaining) days left")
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
            .navigationTitle("Recently Deleted")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { ToolbarButton("Done") { dismiss() } }
            }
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
            .errorAlert($model.errorMessage)
        }
        #if os(macOS)
            .sheetSized(minWidth: 480)
        #endif
    }
}
