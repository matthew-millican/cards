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
                    Button("Recently Deleted (\(model.deletedCount))", action: onShowDeleted)
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
        }
        .confirmationDialog(
            "Delete “\(deckPendingDelete?.title ?? "")”?", isPresented: deleteBinding, titleVisibility: .visible,
            presenting: deckPendingDelete
        ) { deck in
            Button("Delete Deck", role: .destructive) { Task { await model.delete(deck) } }
        } message: { _ in
            Text("It moves to Recently Deleted, and you can restore it within 30 days.")
        }
        .alert("Something went wrong", isPresented: errorBinding) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { deckPendingDelete != nil }, set: { if !$0 { deckPendingDelete = nil } })
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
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
                    "No \(model.statusFilter.rawValue.lowercased()) decks", systemImage: "rectangle.stack")
            }
        }
    }

    private var filterBar: some View {
        VStack(spacing: 8) {
            Picker("Status", selection: $model.statusFilter) {
                ForEach(DeckLibraryViewModel.StatusFilter.allCases) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if !model.availableTags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.availableTags, id: \.self) { tag in
                            Button {
                                model.selectedTag = model.selectedTag == tag ? nil : tag
                            } label: {
                                Text(tag)
                                    .font(.caption)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        model.selectedTag == tag ? Color.accentColor : Color.secondary.opacity(0.15),
                                        in: Capsule()
                                    )
                                    .foregroundStyle(model.selectedTag == tag ? Color.white : Color.primary)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(model.selectedTag == tag ? .isSelected : [])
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
        switch deck.status {
        case .active:
            Button("Mark as Completed") { Task { await model.setStatus(.completed, for: deck) } }
            Button("Archive") { Task { await model.setStatus(.archived, for: deck) } }
        case .completed:
            Button("Reopen") { Task { await model.setStatus(.active, for: deck) } }
            Button("Archive") { Task { await model.setStatus(.archived, for: deck) } }
        case .archived:
            Button("Unarchive") { Task { await model.setStatus(.active, for: deck) } }
        }
        Divider()
        Button("Delete…", role: .destructive) { deckPendingDelete = deck }
    }
}

private struct DeckRow: View {
    let row: DeckLibraryViewModel.Row
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(row.deck.title).font(.headline).lineLimit(2)
            HStack(spacing: 8) {
                Text(row.cardCount == 1 ? "1 card" : "\(row.cardCount) cards")
                if let days = row.deck.daysUntilExam(now: now) { ExamBadge(days: days) }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if !row.deck.tags.isEmpty {
                Text(row.deck.tags.map { "#\($0)" }.joined(separator: " "))
                    .font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("deckRow")
    }
}
