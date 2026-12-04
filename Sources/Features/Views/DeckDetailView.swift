import Domain
import Scheduling
public import SwiftUI
import UniformTypeIdentifiers

public struct DeckDetailView: View {
    private enum Sheet: Identifiable {
        case editDeck
        case newCard
        case editCard(Card)
        case health(CardHealth)
        case importPDF(CardGenerationViewModel)
        case suggestions(SuggestionDraft)

        var id: String {
            switch self {
            case .health(let health): "health-\(health.id)"
            case .editDeck: "editDeck"
            case .newCard: "newCard"
            case .editCard(let card): "card-\(card.id)"
            case .importPDF: "importPDF"
            case .suggestions: "suggestions"
            }
        }
    }

    @State private var model: DeckDetailViewModel
    @State private var sheet: Sheet?
    @State private var confirmDeleteDeck = false
    @State private var cardPendingDelete: Card?
    @State private var isChoosingPDF = false
    /// A PDF to make cards from as soon as the deck has loaded, such as one a new deck was made from.
    @Binding private var startingPDF: PDFImport?

    private let environment: AppEnvironment
    private let changes: ChangeTracker
    private let onStudy: () -> Void
    private let onPractise: () -> Void

    public init(
        deckID: UUID, environment: AppEnvironment, changes: ChangeTracker, startingPDF: Binding<PDFImport?>,
        onStudy: @escaping () -> Void, onPractise: @escaping () -> Void
    ) {
        _startingPDF = startingPDF
        self.environment = environment
        self.changes = changes
        self.onStudy = onStudy
        self.onPractise = onPractise
        _model = State(
            initialValue: DeckDetailViewModel(deckID: deckID, environment: environment, changes: changes))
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
        .task(id: changes.revision) {
            await model.load()
            if let pdf = startingPDF {
                startingPDF = nil
                makeCards(from: pdf)
            }
        }
        .errorAlert($model.errorMessage)
    }

    /// The deck's page, from its title down to its cards.
    @ViewBuilder
    private func panels(for deck: Deck) -> some View {
        DeckHeader(deck: deck, cardCount: model.cards.count, now: environment.clock.now)
        // A deck with no cards has nothing to study: its Cards panel says how to add some.
        if let ready = model.ready, !model.cards.isEmpty {
            DeckStudyPanel(
                ready: ready, canPractise: model.cards.contains { !$0.suspended }, onStudy: onStudy,
                onPractise: onPractise)
        }
        if let draft = model.waitingSuggestions {
            SuggestionsWaitingPanel(count: draft.suggestions.count) { sheet = .suggestions(draft) }
        }
        if model.examHasPassed {
            ExamPassedPanel(
                onComplete: { Task { await model.setStatus(.completed) } }, onSetDate: { sheet = .editDeck })
        } else if let outlook = model.examOutlook {
            ExamPanel(outlook: outlook)
        }
        if model.isSuggestingCompletion {
            LearntPanel(
                onComplete: { Task { await model.setStatus(.completed) } }, onNotYet: { model.dismissSuggestion() })
        }
        outcomesPanel(deck)
        if !model.needsAttention.isEmpty {
            NeedsAttentionPanel(items: model.needsAttention) { sheet = .health($0) }
        }
        if let activity = model.activity, activity.hasHistory {
            Panel("Activity") { DeckActivityView(activity: activity) }
        }
        cardsPanel
    }

    private func content(for deck: Deck) -> some View {
        PageColumn { panels(for: deck) }
            .navigationTitle(deck.title)
            .toolbar { toolbar(for: deck) }
            .sheet(
                item: $sheet, onDismiss: { Task { await model.load() } },
                content: { sheetContent($0, deck: deck).themedSheet() }
            )
            .modifier(PDFOpening(isChoosing: $isChoosingPDF, open: openPDF))
            .confirmationDialog(
                "Delete “\(deck.title)”?", isPresented: $confirmDeleteDeck, titleVisibility: .visible
            ) {
                Button("Delete Deck", role: .destructive) { Task { await model.deleteDeck() } }
            } message: {
                let count = model.cards.count
                Text(
                    """
                    This deck and its \(count.counted("card")) move to Recently Deleted. You can restore them within \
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
        case .importPDF(let generation):
            PDFImportView(model: generation) { self.sheet = .suggestions(generation.draft) }
        case .suggestions(let draft):
            SuggestedCardsView(deck: deck, draft: draft, environment: environment, changes: changes)
        }
    }

    /// Opens a PDF the user chose or dropped, or says why it cannot be used.
    private func openPDF(_ url: URL) {
        do {
            makeCards(from: try PDFImport(url: url))
        } catch {
            model.errorMessage = DeckDetailViewModel.message(for: error)
        }
    }

    private func makeCards(from pdf: PDFImport) {
        guard let deck = model.deck else { return }
        do {
            sheet = .importPDF(try CardGenerationViewModel(pdf: pdf, deck: deck, environment: environment))
        } catch {
            model.errorMessage = "The suggestions already waiting for this deck could not be read."
        }
    }

    // MARK: Sections

    private func outcomesPanel(_ deck: Deck) -> some View {
        Panel("Learning outcomes") {
            if deck.outcomes.isEmpty {
                Text("No learning outcomes yet. Edit the deck to add some.").foregroundStyle(.secondaryText)
            }
            PanelRows(items: model.progress?.outcomes ?? []) { item in
                OutcomeRow(item: item, cardsPerOutcome: model.cardsPerOutcome)
            }
        }
    }

    private var cardsPanel: some View {
        Panel("Cards (\(model.cards.count))") {
            if model.cards.isEmpty {
                EmptyState(
                    "No cards yet", systemImage: "rectangle.on.rectangle.slash",
                    description: "Add multiple choice or free-text cards to this deck."
                ) {
                    Button("Add Card") { sheet = .newCard }
                }
            }
            PanelRows(items: model.cards) { card in
                Button {
                    sheet = .editCard(card)
                } label: {
                    CardRow(card: card, model: model)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Edit") { sheet = .editCard(card) }
                    Button(card.suspended ? "Resume" : "Suspend") { Task { await model.toggleSuspended(card) } }
                    Divider()
                    Button("Delete", role: .destructive) { cardPendingDelete = card }
                }
            }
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
                Button("Make Cards from a PDF…") { isChoosingPDF = true }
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

    /// The outcomes the card evidences, and where it came from: "Find a mean · Lecture 3, p. 12". Nil when there is
    /// nothing to say. "No outcomes linked" is only said in a deck that has outcomes to link.
    private var details: String? {
        let outcomes = card.outcomeIDs.compactMap(model.outcomeText(for:))
        let hasOutcomes = model.deck?.outcomes.isEmpty == false
        let linked = outcomes.isEmpty ? (hasOutcomes ? "No outcomes linked" : nil) : outcomes.joined(separator: " · ")
        let parts = [linked, card.source?.citation].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        ScaledHStack(alignment: .top, spacing: 10) {
            Image(systemName: card.content.kind == .multipleChoice ? "list.bullet.circle" : "text.alignleft")
                .foregroundStyle(.secondaryText)
                .scaledFrame(minWidth: 24, maxWidth: 24)
                .accessibilityLabel(card.content.kind == .multipleChoice ? "Multiple choice" : "Free text")
            ScaledVStack(alignment: .leading, spacing: 4) {
                // A chart would be squeezed into the row, so it is named instead.
                RichText(RichTextParser.summarisingCharts(card.content.prompt), size: 15)
                    .frame(maxHeight: 64, alignment: .top)
                    .clipped()
                ScaledHStack(spacing: 8) {
                    if card.suspended {
                        Label("Suspended", systemImage: "pause.circle.fill").foregroundStyle(.warning)
                    }
                    if card.content.kind == .multipleChoice && !card.showsInAmbient {
                        Label("Not in ambient mode", systemImage: "bell.slash").foregroundStyle(.secondaryText)
                    }
                    if let details { Text(details).lineLimit(1).foregroundStyle(.secondaryText) }
                }
                .scaledFont(.callout)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .opacity(card.suspended ? 0.6 : 1)
    }
}

/// One learning outcome: how much of it is remembered, and whether it has enough cards.
private struct OutcomeRow: View {
    let item: OutcomeProgress
    let cardsPerOutcome: Int

    var body: some View {
        ScaledVStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.outcome.text).scaledFont(.title3)
                Spacer()
                if let recall = item.recall {
                    Text(recall.formatted(.percent.precision(.fractionLength(0))))
                        .scaledFont(.title3, weight: .semibold).monospacedDigit()
                        .accessibilityLabel("\(recall.formatted(.percent.precision(.fractionLength(0)))) remembered")
                }
            }
            if let recall = item.recall { ProgressView(value: recall).accessibilityHidden(true) }
            coverage.scaledFont(.callout)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var coverage: some View {
        if item.cardCount == 0 {
            Label("No cards yet", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.warning)
        } else if item.cardCount < cardsPerOutcome {
            Label(
                "\(item.cardCount) of \(cardsPerOutcome) cards. Add \(cardsPerOutcome - item.cardCount) more.",
                systemImage: "plus.circle"
            )
            .foregroundStyle(.warning)
        } else {
            Text(item.cardCount.counted("card")).foregroundStyle(.secondaryText)
        }
    }
}

/// Opens a PDF chosen with the file picker or dropped on the page, the same way either way.
private struct PDFOpening: ViewModifier {
    @Binding var isChoosing: Bool
    let open: (URL) -> Void

    func body(content: Content) -> some View {
        content
            .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.pdf]) { result in
                if case .success(let url) = result { open(url) }
            }
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first(where: { UTType(filenameExtension: $0.pathExtension) == .pdf }) else {
                    return false
                }
                open(url)
                return true
            }
    }
}
