import Domain
public import SwiftUI

public struct DeckDetailView: View {
    private enum Sheet: Identifiable {
        case editDeck
        case newCard
        case editCard(Card)

        var id: String {
            switch self {
            case .editDeck: "editDeck"
            case .newCard: "newCard"
            case .editCard(let card): "card-\(card.id)"
            }
        }
    }

    @State private var model: DeckDetailViewModel
    @State private var sheet: Sheet?
    @State private var confirmDeleteDeck = false
    @State private var cardPendingDelete: Card?

    private let environment: AppEnvironment
    private let changes: ChangeTracker

    public init(deckID: UUID, environment: AppEnvironment, changes: ChangeTracker) {
        self.environment = environment
        self.changes = changes
        _model = State(
            initialValue: DeckDetailViewModel(
                deckID: deckID, decks: environment.decks, cards: environment.cards, changes: changes,
                clock: environment.clock))
    }

    public var body: some View {
        Group {
            if let deck = model.deck {
                content(for: deck)
            } else if model.isMissing {
                ContentUnavailableView("Deck not found", systemImage: "rectangle.stack.badge.minus")
            } else {
                ProgressView()
            }
        }
        .task(id: changes.revision) { await model.load() }
        .alert("Something went wrong", isPresented: errorBinding) {
            Button("OK") { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
    }

    private func content(for deck: Deck) -> some View {
        List {
            headerSection(deck)
            outcomesSection(deck)
            cardsSection(deck)
        }
        .navigationTitle(deck.title)
        .toolbar { toolbar(for: deck) }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .editDeck:
                DeckEditorView(deck: deck, environment: environment, changes: changes)
            case .newCard:
                CardEditorView(deck: deck, card: nil, environment: environment, changes: changes)
            case .editCard(let card):
                CardEditorView(deck: deck, card: card, environment: environment, changes: changes)
            }
        }
        .confirmationDialog(
            "Delete “\(deck.title)”?", isPresented: $confirmDeleteDeck, titleVisibility: .visible
        ) {
            Button("Delete Deck", role: .destructive) { Task { await model.deleteDeck() } }
        } message: {
            let count = model.cards.count
            Text("This deck and its \(count) cards move to Recently Deleted. You can restore them within 30 days.")
        }
        .confirmationDialog(
            "Delete this card?", isPresented: cardDeleteBinding, titleVisibility: .visible,
            presenting: cardPendingDelete
        ) { card in
            Button("Delete Card", role: .destructive) { Task { await model.deleteCard(card) } }
        } message: { _ in
            Text("This cannot be undone.")
        }
    }

    private var cardDeleteBinding: Binding<Bool> {
        Binding(get: { cardPendingDelete != nil }, set: { if !$0 { cardPendingDelete = nil } })
    }

    // MARK: Sections

    private func headerSection(_ deck: Deck) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    StatusBadge(status: deck.status)
                    if let days = deck.daysUntilExam(now: environment.clock.now) { ExamBadge(days: days) }
                }
                if !deck.tags.isEmpty { TagList(tags: deck.tags) }
                if let completedAt = deck.completedAt, deck.status == .completed {
                    Text("Completed \(completedAt.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func outcomesSection(_ deck: Deck) -> some View {
        Section {
            if deck.outcomes.isEmpty {
                Text("No learning outcomes yet. Edit the deck to add some.").foregroundStyle(.secondary)
            }
            ForEach(model.outcomeCoverage) { item in
                HStack(alignment: .firstTextBaseline) {
                    Text(item.outcome.text)
                    Spacer()
                    if item.cardCount == 0 {
                        Label("No cards", systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange)
                    } else {
                        Text(item.cardCount == 1 ? "1 card" : "\(item.cardCount) cards")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Learning outcomes")
        }
    }

    private func cardsSection(_ deck: Deck) -> some View {
        Section {
            if model.cards.isEmpty {
                ContentUnavailableView {
                    Label("No cards yet", systemImage: "rectangle.on.rectangle.slash")
                } description: {
                    Text("Add multiple choice or free-text cards to this deck.")
                } actions: {
                    Button("Add Card") { sheet = .newCard }
                }
            }
            ForEach(model.cards) { card in
                Button {
                    sheet = .editCard(card)
                } label: {
                    CardRow(card: card, model: model)
                }
                .buttonStyle(.plain)
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) {
                        cardPendingDelete = card
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                    Button {
                        Task { await model.toggleSuspended(card) }
                    } label: {
                        Label(
                            card.suspended ? "Resume" : "Suspend",
                            systemImage: card.suspended ? "play.circle" : "pause.circle")
                    }
                    .tint(.orange)
                }
                .contextMenu {
                    Button("Edit") { sheet = .editCard(card) }
                    Button(card.suspended ? "Resume" : "Suspend") { Task { await model.toggleSuspended(card) } }
                    Divider()
                    Button("Delete", role: .destructive) { cardPendingDelete = card }
                }
            }
        } header: {
            Text("Cards (\(model.cards.count))")
        }
    }

    @ToolbarContentBuilder
    private func toolbar(for deck: Deck) -> some ToolbarContent {
        ToolbarItem {
            Button {
                sheet = .newCard
            } label: {
                Label("Add Card", systemImage: "plus")
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .accessibilityIdentifier("addCardButton")
        }
        ToolbarItem {
            Menu {
                Button("Edit Deck…") { sheet = .editDeck }
                Divider()
                switch deck.status {
                case .active:
                    Button("Mark as Completed") { Task { await model.setStatus(.completed) } }
                    Button("Archive") { Task { await model.setStatus(.archived) } }
                case .completed:
                    Button("Reopen") { Task { await model.setStatus(.active) } }
                    Button("Archive") { Task { await model.setStatus(.archived) } }
                case .archived:
                    Button("Unarchive") { Task { await model.setStatus(.active) } }
                }
                Divider()
                Button("Delete Deck…", role: .destructive) { confirmDeleteDeck = true }
            } label: {
                Label("Deck Actions", systemImage: "ellipsis.circle")
            }
            .accessibilityIdentifier("deckActionsMenu")
        }
    }
}

private struct CardRow: View {
    let card: Card
    let model: DeckDetailViewModel

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: card.content.kind == .multipleChoice ? "list.bullet.circle" : "text.alignleft")
                .foregroundStyle(.secondary)
                .frame(width: 24)
                .accessibilityLabel(card.content.kind == .multipleChoice ? "Multiple choice" : "Free text")
            VStack(alignment: .leading, spacing: 4) {
                RichText(card.content.prompt, size: 15)
                    .frame(maxHeight: 64, alignment: .top)
                    .clipped()
                HStack(spacing: 8) {
                    if card.suspended {
                        Label("Suspended", systemImage: "pause.circle.fill").foregroundStyle(.orange)
                    }
                    if card.outcomeIDs.isEmpty {
                        Text("No outcomes linked").foregroundStyle(.tertiary)
                    } else {
                        Text(card.outcomeIDs.compactMap(model.outcomeText(for:)).joined(separator: " · "))
                            .lineLimit(1).foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
            }
        }
        .contentShape(Rectangle())
        .opacity(card.suspended ? 0.6 : 1)
    }
}
