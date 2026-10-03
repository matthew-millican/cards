import Domain
import Scheduling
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
                deckID: deckID, decks: environment.decks, cards: environment.cards, reviews: environment.reviews,
                changes: changes, clock: environment.clock))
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
        .errorAlert($model.errorMessage)
    }

    private func content(for deck: Deck) -> some View {
        List {
            headerSection(deck)
            if model.examHasPassed {
                examPassedSection
            } else if let outlook = model.examOutlook {
                examSection(outlook)
            }
            if model.isSuggestingCompletion { learntSection }
            outcomesSection(deck)
            if let activity = model.activity, activity.hasHistory {
                Section("Activity") { DeckActivityView(activity: activity) }
            }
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
            "Delete this card?", isPresented: $cardPendingDelete.isPresent(), titleVisibility: .visible,
            presenting: cardPendingDelete
        ) { card in
            Button("Delete Card", role: .destructive) { Task { await model.deleteCard(card) } }
        } message: { _ in
            Text("This cannot be undone.")
        }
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
            ForEach(model.progress?.outcomes ?? []) { item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.outcome.text)
                        Spacer()
                        coverageLabel(item)
                    }
                    if let recall = item.recall {
                        ProgressView(value: recall).accessibilityLabel("Remembered").accessibilityValue(
                            recall.formatted(.percent.precision(.fractionLength(0))))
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
            Label("No cards", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
        } else if item.cardCount < model.cardsPerOutcome {
            Label("Add \(model.cardsPerOutcome - item.cardCount) more", systemImage: "plus.circle")
                .font(.caption).foregroundStyle(.orange)
        } else {
            Text("\(item.cardCount) cards").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var examPassedSection: some View {
        Section {
            Label("The exam date has passed", systemImage: "calendar.badge.exclamationmark").foregroundStyle(.orange)
            Text("Cards are scheduled normally again. Mark the deck completed, or set a new exam date.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Mark Completed") { Task { await model.setStatus(.completed) } }
                Button("Set a New Date") { sheet = .editDeck }
            }
        }
    }

    private func examSection(_ outlook: ExamOutlook) -> some View {
        Section("Exam") {
            if outlook.isOnTrack {
                Label("On track", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Label("Behind", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            if let recall = outlook.predictedRecall {
                LabeledContent("Expected recall on the day") {
                    Text(recall, format: .percent.precision(.fractionLength(0)))
                }
            }
            if outlook.notStarted > 0 {
                Text(
                    """
                    \(outlook.notStarted) cards not started yet. Starting about \(outlook.newCardsPerDay) a day \
                    keeps them on pace.
                    """
                ).font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private var learntSection: some View {
        Section {
            Label("This deck looks learnt", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
            Text(
                """
                Every outcome has enough cards and is still remembered, most cards have lasted long gaps, and each \
                card has been answered correctly in recent sessions.
                """
            ).font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Mark Completed") { Task { await model.setStatus(.completed) } }
                Button("Not Yet") { model.dismissSuggestion() }
            }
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
                DeckStatusActions(status: deck.status) { status in Task { await model.setStatus(status) } }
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
