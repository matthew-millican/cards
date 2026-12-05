import Domain
import SwiftUI

/// A curriculum check's report: what the cards cover of the guide, how well, and since when.
struct CurriculumReportView: View {
    @State private var model: CurriculumReportViewModel
    /// A card opened from a topic, to edit.
    @State private var editing: Card?
    /// Whether the header lists the checked decks, which can be many.
    @State private var showsDecks = false
    private let environment: AppEnvironment
    private let changes: ChangeTracker
    private let onCheckAgain: () -> Void

    init(checkID: UUID, environment: AppEnvironment, changes: ChangeTracker, onCheckAgain: @escaping () -> Void) {
        _model = State(initialValue: CurriculumReportViewModel(checkID: checkID, environment: environment))
        self.environment = environment
        self.changes = changes
        self.onCheckAgain = onCheckAgain
    }

    var body: some View {
        Group {
            if let check = model.check {
                report(check)
            } else if model.isMissing {
                EmptyState("Check not found", systemImage: "list.bullet.clipboard")
            } else {
                ProgressView()
            }
        }
        .task(id: changes.revision) { await model.load() }
        .errorAlert($model.errorMessage)
    }

    private func report(_ check: CurriculumCheck) -> some View {
        PageColumn {
            PageHeader(title: check.guideName) { checkedAgainst(check) }
            if !check.summary.isEmpty { Text(check.summary) }
            statistics(check)
            ForEach(model.groups, id: \.group) { group in
                Panel {
                    Label("\(group.group.title) (\(group.topics.count))", systemImage: group.group.symbol)
                        .scaledFont(.headline)
                        .foregroundStyle(group.group.style)
                        .accessibilityAddTraits(.isHeader)
                    PanelRows(items: group.topics) { row in
                        NavigationLink(value: row.id) { TopicRowView(row: row) }.buttonStyle(.plain)
                    }
                }
            }
            Text("This is the AI's reading of the guide and your cards, and can be wrong.")
                .scaledFont(.callout)
                .foregroundStyle(.secondaryText)
        }
        .navigationTitle(check.guideName)
        .navigationDestination(for: Int.self) { id in
            if let row = model.topics.first(where: { $0.id == id }) {
                TopicCardsView(row: row, model: model) { editing = $0 }
            }
        }
        .toolbar {
            ToolbarItem {
                Button(action: onCheckAgain) { Label("Check Again…", systemImage: "arrow.clockwise") }
                    .help("Check the same guide against the same decks, as they are now")
            }
        }
        .sheet(
            item: $editing, onDismiss: { changes.didChange() },
            content: { card in
                if let deck = model.deck(of: card) {
                    CardEditorView(deck: deck, card: card, environment: environment, changes: changes).themedSheet()
                }
            }
        )
    }

    /// Coverage, how well topics are remembered, and earlier checks of the same guide.
    @ViewBuilder
    private func statistics(_ check: CurriculumCheck) -> some View {
        Panel("Coverage", note: "The guide's topics, by how well your cards cover them.") {
            CoverageView(coverage: model.coverage)
        }
        if !model.remembered.isEmpty {
            Panel(
                "Remembered",
                note: """
                    How likely you are to remember each topic's cards now, least first. Under \
                    \(Int(CurriculumReportViewModel.needsWorkBelow * 100))% needs work.
                    """
            ) {
                RememberedView(topics: model.remembered)
            }
        }
        if model.history.count > 1 {
            Panel("Over time", note: "Every check of this guide, and what your cards covered then.") {
                HistoryView(history: model.history, currentID: check.id)
            }
        }
    }

    /// "Checked 4 Dec 2026 at 14:03 against Statistics", or against "12 decks", with a control to list them.
    @ViewBuilder
    private func checkedAgainst(_ check: CurriculumCheck) -> some View {
        let date = check.checkedAt.formatted(date: .abbreviated, time: .shortened)
        let decks = model.checkedDecks
        if decks.count < 2 {
            Text("Checked \(date) against \(decks.first?.title ?? "decks since deleted")")
        } else {
            Text("Checked \(date) against \(decks.count) decks")
            if showsDecks {
                ForEach(decks) { Text($0.title) }
            }
            Button {
                showsDecks.toggle()
            } label: {
                Text(showsDecks ? "Hide Decks" : "Show Decks").foregroundStyle(.accentText)
            }
            .buttonStyle(.plain)
        }
    }
}

/// A topic of the report: its title and section, the AI's note, and its cards.
private struct TopicRowView: View {
    let row: CurriculumReportViewModel.TopicRow

    var body: some View {
        ScaledHStack(spacing: 8) {
            ScaledVStack(alignment: .leading, spacing: 4) {
                Text(row.topic.title).scaledFont(.headline)
                if let section = row.section {
                    Text(section).scaledFont(.caption).foregroundStyle(.secondaryText)
                }
                if !row.topic.note.isEmpty { Text(row.topic.note) }
                if let cards = Self.cards(row) {
                    Text(cards).scaledFont(.callout).foregroundStyle(.secondaryText)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").foregroundStyle(.secondaryText).accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }

    /// "Partly covered · 3 cards · 42% remembered"; nil for a topic without cards.
    static func cards(_ row: CurriculumReportViewModel.TopicRow) -> String? {
        guard !row.cards.isEmpty, let recall = row.recall else { return nil }
        let coverage = row.group == .needsWork && row.topic.coverage == .partial ? ["Partly covered"] : []
        let remembered = "\(Int((recall * 100).rounded()))% remembered"
        return (coverage + [row.cards.count.counted("card"), remembered]).joined(separator: " · ")
    }
}

/// A topic's cards, each with how well it is remembered; selecting one opens it to edit.
private struct TopicCardsView: View {
    let row: CurriculumReportViewModel.TopicRow
    let model: CurriculumReportViewModel
    let onEdit: (Card) -> Void

    var body: some View {
        PageColumn {
            PageHeader(title: row.topic.title) {
                if !row.topic.note.isEmpty { Text(row.topic.note) }
            }
            Panel("Cards (\(row.cards.count))") {
                if row.cards.isEmpty {
                    Text("No cards cover this topic yet.").foregroundStyle(.secondaryText)
                }
                PanelRows(items: row.cards) { card in
                    Button {
                        onEdit(card)
                    } label: {
                        ScaledVStack(alignment: .leading, spacing: 4) {
                            RichText(RichTextParser.summarisingCharts(card.content.prompt), size: 15)
                            Text(detail(of: card)).scaledFont(.caption).foregroundStyle(.secondaryText)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens the card to edit")
                }
            }
        }
        .navigationTitle(row.topic.title)
    }

    private func detail(of card: Card) -> String {
        let deck = model.deck(of: card)?.title ?? ""
        let remembered = "\(Int((model.recall(of: card) * 100).rounded()))% remembered"
        return deck.isEmpty ? remembered : "\(deck) · \(remembered)"
    }
}
