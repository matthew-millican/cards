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
                        description: Text("Deleted decks stay here for 30 days before they are removed for good."))
                } else {
                    List(model.rows) { row in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(row.deck.title).font(.headline)
                                Text(row.daysRemaining == 1 ? "1 day left" : "\(row.daysRemaining) days left")
                                    .font(.caption).foregroundStyle(.secondary)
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
            .navigationTitle("Recently Deleted")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task(id: changes.revision) { await model.load() }
            .confirmationDialog(
                "Delete permanently?", isPresented: permanentBinding, titleVisibility: .visible,
                presenting: pendingPermanentDelete
            ) { deck in
                Button("Delete “\(deck.title)” Permanently", role: .destructive) {
                    Task { await model.deletePermanently(deck) }
                }
            } message: { _ in
                Text("The deck and all its cards will be removed. This cannot be undone.")
            }
            .alert("Something went wrong", isPresented: errorBinding) {
                Button("OK") { model.errorMessage = nil }
            } message: {
                Text(model.errorMessage ?? "")
            }
        }
        #if os(macOS)
            .frame(minWidth: 480, minHeight: 360)
        #endif
    }

    private var permanentBinding: Binding<Bool> {
        Binding(get: { pendingPermanentDelete != nil }, set: { if !$0 { pendingPermanentDelete = nil } })
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
    }
}
