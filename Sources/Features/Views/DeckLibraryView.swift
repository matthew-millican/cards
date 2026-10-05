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
        // Rows are buttons, not the list's own selection, so the selected row is one colour that the theme controls.
        List {
            ForEach(model.visibleRows) { row in
                Button {
                    selection = row.id
                } label: {
                    DeckRow(row: row, now: now, isSelected: selection == row.id).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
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
        .listStyle(.plain)
        .background(.pageBackground)
        .overlay { emptyState }
        .safeAreaInset(edge: .top, spacing: 0) { filterBar }
        .searchable(text: $model.searchText, placement: .sidebar, prompt: "Search decks")
        .navigationTitle("Decks")
        .background {
            // The Settings shortcut lives here, since the menu's own button only works while the menu is open.
            Button("Settings…", action: onShowSettings)
                .keyboardShortcut(",")
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .toolbar {
            ToolbarItem {
                Button(action: onNewDeck) { Label("New Deck", systemImage: "plus") }
                    .keyboardShortcut("n", modifiers: .command)
                    .accessibilityIdentifier("newDeckButton")
            }
            ToolbarItem {
                PopoverMenu(title: "More", systemImage: "ellipsis.circle") {
                    Button("Needs Attention…", action: onShowAttention)
                    Button("Recently Deleted (\(model.deletedCount))", action: onShowDeleted)
                    Divider()
                    Button("Export Library…") { onExport(false) }
                    Button("Export Library with Review History…") { onExport(true) }
                    Button("Import Library…", action: onImport)
                    Divider()
                    Button("Settings…", action: onShowSettings)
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
        ScaledVStack(spacing: 8) {
            SegmentedChoice(selection: $model.statusFilter, options: DeckStatus.allCases, title: \.title)
                .accessibilityLabel("Status")
            if !model.availableTags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    ScaledHStack(spacing: 6) {
                        ForEach(model.availableTags, id: \.self) { tag in
                            let isSelected = model.selectedTag == tag
                            Button {
                                model.selectedTag = isSelected ? nil : tag
                            } label: {
                                Text(tag)
                                    .scaledFont(.caption)
                                    .scaledPadding(.horizontal, 8)
                                    .scaledPadding(.vertical, 3)
                                    .background(isSelected ? ThemeStyle.accentFill : ThemeStyle.chip, in: Capsule())
                                    .foregroundStyle(isSelected ? ThemeStyle.onAccent : ThemeStyle.primaryText)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                            .accessibilityLabel("Filter by tag \(tag)")
                        }
                    }
                }
            }
        }
        .scaledPadding(.horizontal, 12)
        .scaledPadding(.vertical, 8)
        .background(.pageBackground)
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
    let isSelected: Bool

    /// Text on the selected row sits on the accent colour, so it takes the colour made for that.
    private var secondary: ThemeStyle { isSelected ? .onAccent : .secondaryText }

    var body: some View {
        ScaledVStack(alignment: .leading, spacing: 4) {
            Text(row.deck.title).scaledFont(.headline).lineLimit(2)
                .foregroundStyle(isSelected ? ThemeStyle.onAccent : ThemeStyle.primaryText)
            ScaledHStack(spacing: 8) {
                Text(row.cardCount == 1 ? "1 card" : "\(row.cardCount) cards")
                if let days = row.deck.daysUntilExam(now: now) { ExamBadge(days: days, isOnAccent: isSelected) }
            }
            .scaledFont(.caption)
            .foregroundStyle(secondary)
            if !row.deck.tags.isEmpty {
                Text(row.deck.tags.map { "#\($0)" }.joined(separator: " "))
                    .scaledFont(.caption2).foregroundStyle(secondary).lineLimit(1)
            }
        }
        .scaledPadding(.vertical, 8)
        .scaledPadding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isSelected ? ThemeStyle.accentFill : ThemeStyle.pageBackground, in: RoundedRectangle(cornerRadius: 8)
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("deckRow")
    }
}
