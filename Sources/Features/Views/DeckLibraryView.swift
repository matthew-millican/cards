import Domain
import SwiftUI

/// The sidebar: searchable, filterable list of decks.
struct DeckLibraryView: View {
    @Bindable var model: DeckLibraryViewModel
    @Binding var selection: UUID?
    let now: Date
    let onNewDeck: () -> Void
    let onEditDeck: (Deck) -> Void
    let onShowDeleted: () -> Void
    let onShowAttention: () -> Void
    let onExport: (_ includingHistory: Bool) -> Void
    let onImport: () -> Void
    let onShowSettings: () -> Void

    @State private var deckPendingDelete: Deck?

    var body: some View {
        List(selection: $selection) {
            ForEach(model.visibleRows) { row in
                DeckRow(row: row, now: now)
                    .tag(row.id)
                    .contextMenu { actions(for: row.deck) }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            deckPendingDelete = row.deck
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    }
            }
        }
        .overlay { emptyState }
        .safeAreaInset(edge: .top, spacing: 0) { filterBar }
        .searchable(text: $model.searchText, placement: .sidebar, prompt: "Search decks")
        .navigationTitle("Decks")
        .toolbar {
            ToolbarItem {
                Button(action: onNewDeck) { Label("New Deck", systemImage: "plus") }
                    .keyboardShortcut("n", modifiers: .command)
                    .accessibilityIdentifier("newDeckButton")
            }
            ToolbarItem {
                Menu {
                    Button("Needs Attention…", action: onShowAttention)
                    Button("Recently Deleted (\(model.deletedCount))", action: onShowDeleted)
                    Divider()
                    Button("Export Library…") { onExport(false) }
                    Button("Export Library with Review History…") { onExport(true) }
                    Button("Import Library…", action: onImport)
                    Divider()
                    Button("Settings…", action: onShowSettings).keyboardShortcut(",")
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog(
            "Delete this deck?", isPresented: $deckPendingDelete.isPresent(), titleVisibility: .visible,
            presenting: deckPendingDelete
        ) { deck in
            Button("Delete “\(deck.title)”", role: .destructive) { Task { await model.delete(deck) } }
        } message: { _ in
            Text("It moves to Recently Deleted, and you can restore it within 30 days.")
        }
        .errorAlert($model.errorMessage)
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.hasLoaded, model.visibleRows.isEmpty {
            if model.rows.isEmpty {
                ContentUnavailableView {
                    Label("No decks yet", systemImage: "rectangle.stack")
                } description: {
                    Text("Create a deck to start building flash cards.")
                } actions: {
                    Button("New Deck", action: onNewDeck)
                }
            } else if !model.searchText.isEmpty || model.selectedTag != nil {
                ContentUnavailableView.search(text: model.searchText)
            } else {
                ContentUnavailableView(
                    "No \(model.statusFilter.title.lowercased()) decks", systemImage: "rectangle.stack")
            }
        }
    }

    private var filterBar: some View {
        VStack(spacing: 8) {
            Picker("Status", selection: $model.statusFilter) {
                ForEach(DeckStatus.allCases, id: \.self) { Text($0.title) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if !model.availableTags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.availableTags, id: \.self) { tag in
                            let isSelected = model.selectedTag == tag
                            Button {
                                model.selectedTag = isSelected ? nil : tag
                            } label: {
                                Text(tag)
                                    .scaledFont(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        isSelected ? Color.accentColor : .secondary.opacity(0.15), in: Capsule()
                                    )
                                    .foregroundStyle(isSelected ? Color.white : .primary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .accessibilityLabel("Filter by tag \(tag)")
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    @ViewBuilder
    private func actions(for deck: Deck) -> some View {
        Button("Edit…") { onEditDeck(deck) }
        Divider()
        DeckStatusActions(status: deck.status) { status in Task { await model.setStatus(status, for: deck) } }
        Divider()
        Button("Delete…", role: .destructive) { deckPendingDelete = deck }
    }
}

/// The "complete / reopen / archive" choices valid for a deck in `status`.
struct DeckStatusActions: View {
    let status: DeckStatus
    let change: (DeckStatus) -> Void

    var body: some View {
        switch status {
        case .active:
            Button("Mark as Completed") { change(.completed) }
            Button("Archive") { change(.archived) }
        case .completed:
            Button("Reopen") { change(.active) }
            Button("Archive") { change(.archived) }
        case .archived:
            Button("Unarchive") { change(.active) }
        }
    }
}

private struct DeckRow: View {
    let row: DeckLibraryViewModel.Row
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(row.deck.title).scaledFont(.headline).lineLimit(2)
            HStack(spacing: 8) {
                Text(row.cardCount == 1 ? "1 card" : "\(row.cardCount) cards")
                if let days = row.deck.daysUntilExam(now: now) { ExamBadge(days: days) }
            }
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
            if !row.deck.tags.isEmpty {
                Text(row.deck.tags.map { "#\($0)" }.joined(separator: " "))
                    .scaledFont(.caption2).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("deckRow")
    }
}
