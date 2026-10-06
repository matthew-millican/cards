import Domain
import Scheduling
public import SwiftUI

public struct DeckDetailView: View {
    private enum Sheet: Identifiable {
        case editDeck
        case newCard
        case editCard(Card)
        case health(CardHealth)

        var id: String {
            switch self {
            case .health(let health): "health-\(health.id)"
            case .editDeck: "editDeck"
            case .newCard: "newCard"
            case .editCard(let card): "card-\(card.id)"
            }
        }
    }

    /// The height of the panel shown for a deck with no cards, before the text size is applied.
    private static let emptyPanelHeight: CGFloat = 320

    @State private var model: DeckDetailViewModel
    @State private var sheet: Sheet?
    @State private var confirmDeleteDeck = false
    @State private var cardPendingDelete: Card?

    private let environment: AppEnvironment
    private let changes: ChangeTracker
    private let onStudy: () -> Void
    private let onPractise: () -> Void

    public init(
        deckID: UUID, environment: AppEnvironment, changes: ChangeTracker, onStudy: @escaping () -> Void,
        onPractise: @escaping () -> Void
    ) {
        self.environment = environment
        self.changes = changes
        self.onStudy = onStudy
        self.onPractise = onPractise
        _model = State(
            initialValue: DeckDetailViewModel(
                deckID: deckID, decks: environment.decks, cards: environment.cards, reviews: environment.reviews,
                changes: changes, clock: environment.clock, settings: environment.studySettings))
    }

    public var body: some View {
        Group {
            if let deck = model.deck {
                content(for: deck)
            } else if model.isMissing {
                EmptyState("Deck not found", systemImage: "rectangle.stack.badge.minus")
            } else {
                ProgressView()
            }
        }
        .task(id: changes.revision) { await model.load() }
        .errorAlert($model.errorMessage)
    }

    private func content(for deck: Deck) -> some View {
        List {
            headerSection(deck)
            if model.examHasPassed {
                ExamPassedSection(
                    onComplete: { Task { await model.setStatus(.completed) } }, onSetDate: { sheet = .editDeck })
            } else if let outlook = model.examOutlook {
                ExamSection(outlook: outlook)
            }
            if model.isSuggestingCompletion {
                LearntSection(
                    onComplete: { Task { await model.setStatus(.completed) } }, onNotYet: { model.dismissSuggestion() })
            }
            outcomesSection(deck)
            if !model.needsAttention.isEmpty {
                NeedsAttentionSection(items: model.needsAttention) { sheet = .health($0) }
            }
            if let activity = model.activity, activity.hasHistory {
                ScaledSection("Activity") { DeckActivityView(activity: activity) }
            }
            cardsSection(deck)
        }
        .background(.pageBackground)
        .navigationTitle(deck.title)
        .toolbar { toolbar(for: deck) }
        .sheet(item: $sheet) { sheetContent($0, deck: deck).themedSheet() }
        .confirmationDialog(
            "Delete “\(deck.title)”?", isPresented: $confirmDeleteDeck, titleVisibility: .visible
        ) {
            Button("Delete Deck", role: .destructive) { Task { await model.deleteDeck() } }
        } message: {
            let count = model.cards.count
            Text(
                """
                This deck and its \(count) cards move to Recently Deleted. You can restore them within \
                \(Deck.retentionDays) days.
                """)
        }
        .confirmationDialog(
            "Delete this card?", isPresented: $cardPendingDelete.isPresent(), titleVisibility: .visible,
            presenting: cardPendingDelete
        ) { card in
            Button("Delete Card", role: .destructive) { Task { await model.deleteCard(card) } }
        } message: { _ in
            Text("This cannot be undone.")
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: Sheet, deck: Deck) -> some View {
        switch sheet {
        case .editDeck:
            DeckEditorView(deck: deck, environment: environment, changes: changes)
        case .newCard:
            CardEditorView(deck: deck, card: nil, environment: environment, changes: changes)
        case .editCard(let card):
            CardEditorView(deck: deck, card: card, environment: environment, changes: changes)
        case .health(let health):
            CardHealthDetailView(health: health, deck: deck, environment: environment, changes: changes)
        }
    }

    // MARK: Sections

    private func headerSection(_ deck: Deck) -> some View {
        ScaledSection {
            ScaledVStack(alignment: .leading, spacing: 8) {
                FittingStack(spacing: 12) {
                    StatusBadge(status: deck.status)
                    if let days = deck.daysUntilExam(now: environment.clock.now) { ExamBadge(days: days) }
                }
                if !deck.tags.isEmpty { TagList(tags: deck.tags) }
                if let ready = model.ready {
                    FittingStack(spacing: 12) {
                        Button("Study This Deck", action: onStudy)
                            .buttonStyle(.prominent)
                            .disabled(ready.total == 0)
                            .accessibilityIdentifier("studyDeckButton")
                        Text(ready.summary).foregroundStyle(.secondaryText)
                        Button("Practise All Cards", action: onPractise)
                            .disabled(!model.cards.contains { !$0.suspended })
                            .help("Go through every card, due or not. Practice changes no schedule.")
                            .accessibilityIdentifier("practiseButton")
                    }
                }
                if let completedAt = deck.completedAt, deck.status == .completed {
                    Text("Completed \(completedAt.formatted(date: .abbreviated, time: .omitted))")
                        .scaledFont(.caption).foregroundStyle(.secondaryText)
                }
            }
        }
    }

    private func outcomesSection(_ deck: Deck) -> some View {
        ScaledSection {
            if deck.outcomes.isEmpty {
                Text("No learning outcomes yet. Edit the deck to add some.").foregroundStyle(.secondaryText)
            }
            ForEach(model.progress?.outcomes ?? []) { item in
                ScaledVStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.outcome.text)
                        Spacer()
                        coverageLabel(item)
                    }
                    if let recall = item.recall {
                        ScaledHStack(spacing: 10) {
                            ProgressView(value: recall).accessibilityHidden(true)
                            Text("\(recall.formatted(.percent.precision(.fractionLength(0)))) remembered")
                                .scaledFont(.caption).monospacedDigit().foregroundStyle(.secondaryText)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Learning outcomes")
        }
    }

    @ViewBuilder
    private func coverageLabel(_ item: OutcomeProgress) -> some View {
        if item.cardCount == 0 {
            Label("No cards", systemImage: "exclamationmark.triangle.fill").scaledFont(.caption).foregroundStyle(
                .warning)
        } else if item.cardCount < model.cardsPerOutcome {
            Label("Add \(model.cardsPerOutcome - item.cardCount) more", systemImage: "plus.circle")
                .scaledFont(.caption).foregroundStyle(.warning)
        } else {
            Text("\(item.cardCount) cards").scaledFont(.caption).foregroundStyle(.secondaryText)
        }
    }

    /// Centred in the panel, which is one solid colour from edge to edge.
    private var emptyCards: some View {
        EmptyState(
            "No cards yet", systemImage: "rectangle.on.rectangle.slash",
            description: "Add multiple choice or free-text cards to this deck."
        ) {
            Button("Add Card") { sheet = .newCard }
        }
        .frame(maxWidth: .infinity, minHeight: Self.emptyPanelHeight)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Rectangle().fill(.surface))
    }

    private func cardsSection(_ deck: Deck) -> some View {
        ScaledSection {
            if model.cards.isEmpty {
                emptyCards
            }
            ForEach(model.cards) { card in
                Button {
                    sheet = .editCard(card)
                } label: {
                    CardRow(card: card, model: model).contentShape(Rectangle())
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
            .help("Add a card to this deck (⇧⌘N)")
            .accessibilityIdentifier("addCardButton")
        }
        ToolbarItem {
            PopoverMenu(title: "Deck Actions", systemImage: "ellipsis.circle") {
                Button("Edit Deck…") { sheet = .editDeck }
                Divider()
                DeckStatusActions(status: deck.status) { status in Task { await model.setStatus(status) } }
                Divider()
                Button("Delete Deck…", role: .destructive) { confirmDeleteDeck = true }
            }
            .help("Edit, complete, archive or delete this deck")
            .accessibilityIdentifier("deckActionsMenu")
        }
    }
}

private struct CardRow: View {
    let card: Card
    let model: DeckDetailViewModel

    var body: some View {
        ScaledHStack(alignment: .top, spacing: 10) {
            Image(systemName: card.content.kind == .multipleChoice ? "list.bullet.circle" : "text.alignleft")
                .foregroundStyle(.secondaryText)
                .scaledFrame(minWidth: 24, maxWidth: 24)
                .accessibilityLabel(card.content.kind == .multipleChoice ? "Multiple choice" : "Free text")
            ScaledVStack(alignment: .leading, spacing: 4) {
                RichText(card.content.prompt, size: 15)
                    .frame(maxHeight: 64, alignment: .top)
                    .clipped()
                ScaledHStack(spacing: 8) {
                    if card.suspended {
                        Label("Suspended", systemImage: "pause.circle.fill").foregroundStyle(.warning)
                    }
                    if card.outcomeIDs.isEmpty {
                        Text("No outcomes linked").foregroundStyle(.secondaryText)
                    } else {
                        Text(card.outcomeIDs.compactMap(model.outcomeText(for:)).joined(separator: " · "))
                            .lineLimit(1).foregroundStyle(.secondaryText)
                    }
                }
                .scaledFont(.caption)
            }
        }
        .contentShape(Rectangle())
        .opacity(card.suspended ? 0.6 : 1)
    }
}
