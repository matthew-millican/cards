import Domain
import SwiftUI
import UniformTypeIdentifiers

/// The Curriculum Checker: the latest check of decks against a revision guide, or a new one being set up.
struct CurriculumCheckerView: View {
    @State private var model: CurriculumCheckerViewModel
    @State private var isChoosingGuide = false
    /// A card opened from a topic, to edit.
    @State private var editing: Card?
    @Environment(\.dismiss) private var dismiss
    private let environment: AppEnvironment
    private let changes: ChangeTracker

    init(environment: AppEnvironment, changes: ChangeTracker) {
        _model = State(initialValue: CurriculumCheckerViewModel(environment: environment))
        self.environment = environment
        self.changes = changes
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.phase == .report {
                    report
                } else {
                    setUp
                }
            }
            .formStyle(.grouped)
            .background(.pageBackground)
            .disabled(model.isWorking)
            .themedToolbar()
            .sheetTitle("Curriculum Checker")
            .navigationDestination(for: Int.self) { id in
                if let row = model.groups.flatMap(\.topics).first(where: { $0.id == id }) {
                    TopicCardsView(row: row, model: model) { editing = $0 }
                }
            }
            .errorAlert($model.errorMessage)
        }
        .fileImporter(isPresented: $isChoosingGuide, allowedContentTypes: [.pdf, .plainText]) { result in
            if case .success(let url) = result { model.chooseGuide(at: url) }
        }
        .sheet(
            item: $editing, onDismiss: { Task { await model.load() } },
            content: { card in
                if let deck = model.deck(of: card) {
                    CardEditorView(deck: deck, card: card, environment: environment, changes: changes).themedSheet()
                }
            }
        )
        .sheetActions(status: { status }, { actions })
        .interactiveDismissDisabled(model.isWorking)
        .task { await model.load() }
        #if os(macOS)
            .sheetSized(minWidth: 560, idealHeight: 680)
        #endif
    }

    // MARK: The report

    @ViewBuilder
    private var report: some View {
        if let check = model.check {
            Form {
                ScaledSection {
                    Label(check.guideName, systemImage: "list.bullet.clipboard").scaledFont(.headline)
                    Text(reportDetail(check)).foregroundStyle(.secondaryText)
                    if !check.summary.isEmpty { Text(check.summary) }
                    Button("Check Another Guide or Decks…") { model.newCheck() }
                }
                ForEach(model.groups, id: \.group) { group in
                    ScaledSection {
                        ForEach(group.topics) { row in
                            NavigationLink(value: row.id) { TopicRowView(row: row) }
                        }
                    } header: {
                        GroupHeader(group: group.group, count: group.topics.count)
                    }
                }
                ScaledSection {
                    EmptyView()
                } footer: {
                    Text(
                        """
                        This is the AI's reading of the guide and your cards, and can be wrong. "Needs work" is worked \
                        out as you study: a topic needs work while its cards are less than \
                        \(Int(CurriculumCheckerViewModel.needsWorkBelow * 100))% remembered.
                        """)
                }
            }
        }
    }

    private func reportDetail(_ check: CurriculumCheck) -> String {
        let decks = model.checkedDecks.map(\.title)
        let names = decks.isEmpty ? "decks since deleted" : ListFormatter.localizedString(byJoining: decks)
        return "Checked \(check.checkedAt.formatted(date: .abbreviated, time: .shortened)) against \(names)"
    }

    // MARK: A new check

    private var setUp: some View {
        Form {
            ScaledSection {
                if let name = model.guideName {
                    Label(name, systemImage: "doc.text").scaledFont(.headline)
                }
                Button(model.guideName == nil ? "Choose a Guide…" : "Choose Another Guide…") { isChoosingGuide = true }
                    .accessibilityIdentifier("chooseGuideButton")
            } header: {
                Text("Revision guide")
            } footer: {
                Text(
                    """
                    The list of topics for the exam, as a PDF or a text file. For a Word or PowerPoint file, export \
                    it as a PDF first.
                    """)
            }
            ScaledSection {
                if model.decks.isEmpty {
                    Text("There are no active decks to check.").foregroundStyle(.secondaryText)
                }
                ForEach(model.decks) { deck in
                    Toggle(deck.title, isOn: chosen(deck))
                }
            } header: {
                Text("Decks to check")
            }
            ScaledSection {
                costRows
            } header: {
                Text("Cost")
            } footer: {
                Text(
                    """
                    Working out the cost and checking send the guide, and the chosen decks' titles, learning \
                    outcomes, questions and answers, to Anthropic. Explanations and your study history are not sent.
                    """)
            }
        }
    }

    private func chosen(_ deck: Deck) -> Binding<Bool> {
        Binding(
            get: { model.chosenDeckIDs.contains(deck.id) },
            set: { isOn in
                if isOn { model.chosenDeckIDs.insert(deck.id) } else { model.chosenDeckIDs.remove(deck.id) }
            })
    }

    @ViewBuilder
    private var costRows: some View {
        switch model.phase {
        case .report, .choosing:
            Text("Work out the cost before checking.").foregroundStyle(.secondaryText)
        case .estimating:
            ProgressView("Counting…")
        case .estimated(let estimate):
            let dollars = FloatingPointFormatStyle<Double>.Currency(code: "USD")
            LabeledContent("Estimated cost") { Text(estimate.cost, format: dollars) }
            LabeledContent("Left of this month's AI limit") { Text(model.remainingBudget, format: dollars) }
            if !model.isAffordable {
                Label(
                    "That is more than is left of this month's limit. Choose fewer decks, or raise the limit in "
                        + "Settings.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(.warning)
            }
        case .checking:
            ProgressView("Checking the guide against your cards…")
        }
    }

    // MARK: Actions

    @ViewBuilder
    private var status: some View {
        switch model.phase {
        case .estimated(let estimate):
            Text("About \(estimate.cost.formatted(.currency(code: "USD")))").foregroundStyle(.secondaryText)
        case .checking:
            ScaledHStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Checking…").foregroundStyle(.secondaryText)
            }
        case .report, .choosing, .estimating:
            EmptyView()
        }
    }

    @ViewBuilder
    private var actions: some View {
        switch model.phase {
        case .report:
            Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
            Button("Check Again") { Task { await model.checkAgain() } }
                .buttonStyle(.prominent)
                .keyboardShortcut(.defaultAction)
                .help("Check the same guide against the same decks, as they are now")
        case .choosing, .estimating, .estimated, .checking:
            if model.check != nil {
                Button("Back to Report") { model.showReport() }.disabled(model.isWorking)
            } else {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(model.isWorking)
            }
            if case .estimated = model.phase {
                Button("Check") { Task { await model.runCheck() } }
                    .buttonStyle(.prominent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.isAffordable)
                    .accessibilityIdentifier("runCheckButton")
            } else {
                Button("Work Out the Cost") { Task { await model.estimate() } }
                    .buttonStyle(.prominent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canEstimate)
                    .accessibilityIdentifier("estimateCheckButton")
            }
        }
    }
}

/// A group's heading: its name and count, with a symbol and colour, so it is not told by colour alone.
private struct GroupHeader: View {
    let group: CurriculumCheckerViewModel.Group
    let count: Int

    var body: some View {
        let (symbol, style): (String, ThemeStyle) =
            switch group {
            case .missing: ("xmark.circle.fill", .danger)
            case .partial: ("circle.lefthalf.filled", .warning)
            case .needsWork: ("arrow.clockwise.circle.fill", .warning)
            case .covered: ("checkmark.circle.fill", .success)
            }
        Label("\(group.title) (\(count))", systemImage: symbol).foregroundStyle(style)
    }
}

/// A topic of the report: its title and section, the AI's note, and its cards.
private struct TopicRowView: View {
    let row: CurriculumCheckerViewModel.TopicRow

    var body: some View {
        ScaledVStack(alignment: .leading, spacing: 4) {
            Text(row.topic.title).scaledFont(.headline)
            if let section = row.topic.section { Text(section).scaledFont(.caption).foregroundStyle(.secondaryText) }
            if !row.topic.note.isEmpty { Text(row.topic.note) }
            if let cards = TopicRowView.cards(row) {
                Text(cards).scaledFont(.callout).foregroundStyle(.secondaryText)
            }
        }
        .scaledPadding(.vertical, 2)
    }

    /// "Partly covered · 3 cards · 42% remembered"; nil for a topic without cards.
    static func cards(_ row: CurriculumCheckerViewModel.TopicRow) -> String? {
        guard !row.cards.isEmpty, let recall = row.recall else { return nil }
        let coverage = row.group == .needsWork && row.topic.coverage == .partial ? ["Partly covered"] : []
        let remembered = "\(Int((recall * 100).rounded()))% remembered"
        return (coverage + [row.cards.count.counted("card"), remembered]).joined(separator: " · ")
    }
}

/// A topic's cards, each with how well it is remembered; selecting one opens it to edit.
private struct TopicCardsView: View {
    let row: CurriculumCheckerViewModel.TopicRow
    let model: CurriculumCheckerViewModel
    let onEdit: (Card) -> Void

    var body: some View {
        Form {
            if !row.topic.note.isEmpty {
                ScaledSection { Text(row.topic.note) }
            }
            ScaledSection {
                if row.cards.isEmpty {
                    Text("No cards cover this topic yet.").foregroundStyle(.secondaryText)
                }
                ForEach(row.cards) { card in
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
            } header: {
                Text("Cards")
            }
        }
        .formStyle(.grouped)
        .background(.pageBackground)
        .navigationTitle(row.topic.title)
    }

    private func detail(of card: Card) -> String {
        let deck = model.deck(of: card)?.title ?? ""
        let remembered = "\(Int((model.recall(of: card) * 100).rounded()))% remembered"
        return deck.isEmpty ? remembered : "\(deck) · \(remembered)"
    }
}
