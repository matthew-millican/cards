import Domain
import Scheduling
import SwiftUI

/// The sidebar: searchable, filterable list of decks.
struct DeckLibraryView: View {
    @Bindable var model: DeckLibraryViewModel
    @Binding var selection: UUID?
    /// True while the Today screen is shown, so its row is highlighted.
    let isShowingToday: Bool
    /// How many cards are ready across every active deck.
    let cardsReady: Int
    /// How many cards are ready in each active deck, by deck id.
    let readyByDeck: [UUID: StudyQueue.Ready]
    let now: Date
    let onShowToday: () -> Void
    let onNewDeck: () -> Void
    let onEditDeck: (Deck) -> Void
    let onShowDeleted: () -> Void
    let onShowAttention: () -> Void
    let onExport: (_ includingHistory: Bool) -> Void
    let onImport: () -> Void
    let onNewDeckFromPDF: () -> Void
    let onShowSettings: () -> Void

    @State private var deckPendingDelete: Deck?
    @State private var showsAllTags = false
    /// Whether the deck list has the keyboard, so the arrow keys move through it.
    @FocusState private var isListFocused: Bool
    /// How many lines of tag chips the filter shows before offering "Show all".
    private static let collapsedTagLines = 2

    var body: some View {
        ScrollViewReader { proxy in
            deckList
                // The selected row's own colour shows where the keyboard is, so the list draws no focus ring.
                .focusable()
                .focusEffectDisabled()
                .focused($isListFocused)
                // The list takes the keyboard when the window opens, so the arrow keys work without a click first.
                // The window would otherwise give it to the search field.
                .task { isListFocused = true }
                .onKeyPress(.upArrow) { moveSelection(by: -1, scrolling: proxy) }
                .onKeyPress(.downArrow) { moveSelection(by: 1, scrolling: proxy) }
        }
        .listStyle(.plain)
        .background(.pageBackground)
        .overlay { emptyState }
        .safeAreaInset(edge: .top, spacing: 0) { filterBar }
        .navigationTitle("Decks")
        #if os(iOS)
            // The filter bar sits where a large title would go, so iOS would leave a gap for one it cannot show.
            .navigationBarTitleDisplayMode(.inline)
            .background {
                // ⌘, opens Settings. On the Mac the Settings window's own menu item has it.
                Button("Settings…", action: onShowSettings)
                .keyboardShortcut(",")
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            }
        #endif
        .toolbar {
            ToolbarItem {
                Button(action: onNewDeck) { Label("New Deck", systemImage: "plus") }
                    .keyboardShortcut("n", modifiers: .command)
                    .help("New deck (⌘N)")
                    .accessibilityIdentifier("newDeckButton")
            }
            ToolbarItem {
                PopoverMenu(title: "More", systemImage: "ellipsis.circle") {
                    Button("New Deck from a PDF…", action: onNewDeckFromPDF)
                    Divider()
                    Button("Needs Attention…", action: onShowAttention)
                    Button("Recently Deleted (\(model.deletedCount))", action: onShowDeleted)
                    Divider()
                    Button("Export Library…") { onExport(false) }
                    Button("Export Library with Review History…") { onExport(true) }
                    Button("Import Library…", action: onImport)
                    Divider()
                    Button("Settings…", action: onShowSettings)
                }
                .help("New deck from a PDF, Needs Attention, Recently Deleted, import and export, and Settings")
            }
        }
        .confirmationDialog(
            "Delete this deck?", isPresented: $deckPendingDelete.isPresent(), titleVisibility: .visible,
            presenting: deckPendingDelete
        ) { deck in
            Button("Delete “\(deck.title)”", role: .destructive) { Task { await model.delete(deck) } }
        } message: { _ in
            Text("It moves to Recently Deleted, and you can restore it within \(Deck.retentionDays) days.")
        }
        .errorAlert($model.errorMessage)
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.hasLoaded, model.visibleRows.isEmpty {
            if model.rows.isEmpty {
                EmptyState(
                    "No decks yet", systemImage: "rectangle.stack",
                    description: "Create a deck to start building flash cards."
                ) {
                    Button("New Deck", action: onNewDeck)
                }
            } else if !model.searchText.isEmpty || model.selectedTag != nil {
                let title =
                    model.searchText.isEmpty
                    ? "No matching decks" : "No results for \u{201C}\(model.searchText)\u{201D}"
                EmptyState(title, systemImage: "magnifyingglass", description: "Try another search or tag.")
            } else {
                EmptyState("No \(model.statusFilter.title.lowercased()) decks", systemImage: "rectangle.stack")
            }
        }
    }

    private var deckList: some View {
        // Rows are buttons, not the list's own selection, so the selected row is one colour that the theme controls.
        List {
            ForEach(model.visibleRows) { row in
                Button {
                    selection = row.id
                    // A click on a button does not move the keyboard on the Mac, so the list takes it here.
                    isListFocused = true
                } label: {
                    DeckRow(
                        row: row, cardsReady: readyByDeck[row.id]?.total ?? 0, now: now,
                        isSelected: selection == row.id)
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
    }

    /// The arrow keys move the selection through the decks shown, keeping the selected one in view.
    private func moveSelection(by step: Int, scrolling proxy: ScrollViewProxy) -> KeyPress.Result {
        let rows = model.visibleRows
        guard !rows.isEmpty else { return .ignored }
        let next =
            rows.firstIndex { $0.id == selection }.map { min(max($0 + step, 0), rows.count - 1) }
            ?? (step > 0 ? 0 : rows.count - 1)
        selection = rows[next].id
        proxy.scrollTo(rows[next].id)
        return .handled
    }

    private var filterBar: some View {
        ScaledVStack(spacing: 8) {
            todayRow
            SearchField(prompt: "Search decks", text: $model.searchText)
            SegmentedChoice(selection: $model.statusFilter, options: DeckStatus.allCases, title: \.title)
                .accessibilityLabel("Status")
            if !model.availableTags.isEmpty { tagFilter }
        }
        .scaledPadding(.horizontal, 12)
        .scaledPadding(.vertical, 8)
        .background(.pageBackground)
    }

    /// Always at the top, above the search, so the overview is one click away whatever the list shows.
    private var todayRow: some View {
        Button(action: onShowToday) {
            ScaledHStack(spacing: 8) {
                Label("Today", systemImage: "sun.max").scaledFont(.headline)
                Spacer(minLength: 0)
                if cardsReady > 0 { Text("\(cardsReady) ready").scaledFont(.caption).monospacedDigit() }
            }
            .foregroundStyle(isShowingToday ? ThemeStyle.onAccent : ThemeStyle.primaryText)
            .sidebarRow(isSelected: isShowingToday)
        }
        .buttonStyle(.plain)
        .keyboardShortcut("t")
        .help("Today (⌘T)")
        .accessibilityAddTraits(isShowingToday ? .isSelected : [])
        .accessibilityIdentifier("todayRow")
    }

    /// Every tag as a chip, wrapping onto up to two lines, with a control to show the rest.
    private var tagFilter: some View {
        FlowLayout(maxLines: Self.collapsedTagLines, isExpanded: showsAllTags) {
            ForEach(model.availableTags, id: \.self) { tag in
                let isSelected = model.selectedTag == tag
                Button {
                    model.selectedTag = isSelected ? nil : tag
                } label: {
                    chip(tag, isSelected: isSelected)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityLabel("Filter by tag \(tag)")
            }
            Button {
                showsAllTags.toggle()
            } label: {
                Text(showsAllTags ? "Show fewer" : "Show all")
                    .scaledFont(.caption)
                    .scaledPadding(.horizontal, 8)
                    .scaledPadding(.vertical, 3)
                    .foregroundStyle(.accentText)
            }
            .buttonStyle(.plain)
            .flowToggle()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chip(_ tag: String, isSelected: Bool) -> some View {
        Text(tag)
            .scaledFont(.caption)
            .scaledPadding(.horizontal, 8)
            .scaledPadding(.vertical, 3)
            .background(isSelected ? ThemeStyle.accentFill : ThemeStyle.chip, in: Capsule())
            .foregroundStyle(isSelected ? ThemeStyle.onAccent : ThemeStyle.primaryText)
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
    let cardsReady: Int
    let now: Date
    let isSelected: Bool

    /// Text on the selected row sits on the accent colour, so it takes the colour made for that.
    private var secondary: ThemeStyle { isSelected ? .onAccent : .secondaryText }

    /// For example "24 cards · 13 ready".
    private var counts: String {
        let cards = row.cardCount.counted("card")
        return cardsReady > 0 ? "\(cards) · \(cardsReady) ready" : cards
    }

    var body: some View {
        ScaledVStack(alignment: .leading, spacing: 4) {
            Text(row.deck.title).scaledFont(.headline).lineLimit(2)
                .foregroundStyle(isSelected ? ThemeStyle.onAccent : ThemeStyle.primaryText)
            // The exam has a line of its own: the sidebar is too narrow for it beside the counts at most text sizes.
            Text(counts)
                .scaledFont(.callout)
                .foregroundStyle(secondary)
            if let days = row.deck.daysUntilExam(now: now) {
                ExamBadge(days: days, isOnAccent: isSelected).scaledFont(.callout)
            }
            if !row.deck.tags.isEmpty {
                TagSummary(tags: row.deck.tags).scaledFont(.caption).foregroundStyle(secondary)
            }
        }
        .sidebarRow(isSelected: isSelected)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("deckRow")
    }
}

extension View {
    /// A row of the sidebar: the accent colour behind it when selected, the page colour otherwise.
    fileprivate func sidebarRow(isSelected: Bool) -> some View {
        scaledPadding(.vertical, 8)
            .scaledPadding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? ThemeStyle.accentFill : ThemeStyle.pageBackground, in: RoundedRectangle(cornerRadius: 8)
            )
            .contentShape(Rectangle())
    }
}
