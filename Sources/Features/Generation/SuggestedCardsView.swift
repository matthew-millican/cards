import Domain
import SwiftUI

/// The cards the AI suggested for a deck, to keep, discard or edit before the kept ones are added. With the keyboard:
/// the arrow keys move through them, Space keeps or discards, and Return edits.
struct SuggestedCardsView: View {
    @State private var model: SuggestedCardsViewModel
    @State private var selection: UUID?
    @State private var editing: Card?
    @State private var confirmDiscard = false
    @Environment(\.dismiss) private var dismiss
    private let environment: AppEnvironment
    private let changes: ChangeTracker

    init(deck: Deck, draft: SuggestionDraft, environment: AppEnvironment, changes: ChangeTracker) {
        _model = State(
            initialValue: SuggestedCardsViewModel(deck: deck, draft: draft, environment: environment, changes: changes))
        self.environment = environment
        self.changes = changes
    }

    var body: some View {
        NavigationStack {
            ScaledVStack(alignment: .leading, spacing: 0) {
                header
                list
            }
            .background(.pageBackground)
            .themedToolbar()
            .navigationTitle("Suggested Cards")
            .errorAlert($model.errorMessage)
        }
        .sheetActions {
            Button("Discard All…") { confirmDiscard = true }
            Button(model.keptCount == 1 ? "Add 1 Card" : "Add \(model.keptCount) Cards") {
                Task { await model.addKeptCards() }
            }
            .buttonStyle(.prominent)
            .keyboardShortcut(.defaultAction)
            .disabled(model.keptCount == 0)
            .accessibilityIdentifier("addSuggestionsButton")
        }
        .sheet(item: $editing) { card in
            CardEditorView(suggestion: card, deck: model.deck, environment: environment, changes: changes) {
                model.replace($0)
            }
            .themedSheet()
        }
        .confirmationDialog("Discard every suggestion?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Discard All", role: .destructive) { model.discardDraft() }
        } message: {
            Text("None of them will be added. Making them again costs the same as before.")
        }
        .onChange(of: model.isDone) { _, isDone in if isDone { dismiss() } }
        .task { await model.load() }
        #if os(macOS)
            .sheetSized(minWidth: 620, idealHeight: 680)
        #endif
    }

    private var header: some View {
        ScaledVStack(alignment: .leading, spacing: 12) {
            Text(summary).scaledFont(.title3, weight: .semibold)
            if model.draft.unusable > 0 {
                Text(model.draft.unusableText(afterSummary: true))
                    .foregroundStyle(.secondaryText)
            }
            if !model.draft.failedPages.isEmpty {
                Label(
                    PageRanges.text(model.draft.failedPages)
                        + " were not read. Import the PDF again to make cards from them.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .foregroundStyle(.warning)
            }
            SegmentedChoice(selection: $model.filter, options: SuggestedCardsViewModel.Filter.allCases, title: \.title)
                .accessibilityLabel("Show")
            FittingStack {
                Button("Keep All Shown") { model.setKeptForVisible(true) }
                Button("Discard All Shown") { model.setKeptForVisible(false) }
            }
        }
        .scaledPadding(20)
    }

    private var summary: String {
        let count = model.draft.suggestions.count
        return "\(count.counted("suggestion")) for “\(model.deck.title)”, \(model.keptCount) kept"
    }

    private var list: some View {
        List(model.visibleSuggestions, selection: $selection) { suggestion in
            SuggestionRow(
                suggestion: suggestion, problems: model.problems(with: suggestion),
                outcomes: model.deck.outcomes.filter { suggestion.card.outcomeIDs.contains($0.id) }.map(\.text),
                onToggle: { model.setKept(!suggestion.isKept, for: suggestion.id) },
                onEdit: { editing = suggestion.card })
        }
        .onKeyPress(.space) {
            guard let selected = model.draft.suggestions.first(where: { $0.id == selection }) else { return .ignored }
            model.setKept(!selected.isKept, for: selected.id)
            return .handled
        }
        .onKeyPress(.return) {
            guard let selected = model.draft.suggestions.first(where: { $0.id == selection }) else { return .ignored }
            editing = selected.card
            return .handled
        }
        .overlay {
            if model.visibleSuggestions.isEmpty {
                EmptyState("Nothing to show", systemImage: "line.3.horizontal.decrease.circle")
            }
        }
    }
}

/// One suggestion: whether it is kept, the question and its answer, where it came from, and anything to check.
private struct SuggestionRow: View {
    /// How much a discarded suggestion fades, so the kept ones stand out.
    private static let discardedOpacity = 0.55

    let suggestion: Suggestion
    let problems: [String]
    let outcomes: [String]
    let onToggle: () -> Void
    let onEdit: () -> Void

    var body: some View {
        ScaledHStack(alignment: .top, spacing: 12) {
            Button(action: onToggle) {
                Image(systemName: suggestion.isKept ? "checkmark.circle.fill" : "circle")
                    .scaledFont(.title3)
                    .foregroundStyle(suggestion.isKept ? ThemeStyle.accentText : ThemeStyle.secondaryText)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(suggestion.isKept ? "Kept" : "Discarded")
            .accessibilityHint("Keeps or discards this suggestion")
            ScaledVStack(alignment: .leading, spacing: 6) {
                RichText(suggestion.card.content.prompt, size: 15)
                RichText("Answer: " + answer, size: 13).foregroundStyle(.secondaryText)
                Text(details).scaledFont(.callout).foregroundStyle(.secondaryText)
                ForEach(problems, id: \.self) { problem in
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .scaledFont(.callout).foregroundStyle(.warning)
                }
            }
            .opacity(suggestion.isKept ? 1 : Self.discardedOpacity)
            Spacer(minLength: 0)
            Button("Edit", action: onEdit)
        }
        .scaledPadding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private var answer: String {
        switch suggestion.card.content {
        case .multipleChoice(_, let options, let correct): options.first { $0.id == correct }?.text ?? ""
        case .freeText(_, let reference, _): reference
        }
    }

    /// For example "Multiple choice · Lecture 3, p. 12 · Find a mean".
    private var details: String {
        let kind = suggestion.card.content.kind == .multipleChoice ? "Multiple choice" : "Written"
        return ([kind, suggestion.card.source?.citation] + outcomes).compactMap { $0 }.joined(separator: " · ")
    }
}

extension SuggestedCardsViewModel.Filter {
    var title: String {
        switch self {
        case .all: "All"
        case .kept: "Kept"
        case .discarded: "Discarded"
        case .problems: "To check"
        }
    }
}

extension CardSource {
    /// Where the card came from, as a reader would cite it: "Lecture 3, p. 12" or "Lecture 3, pp. 12–13".
    var citation: String {
        pages.count == 1
            ? "\(document), p. \(pages.lowerBound)" : "\(document), pp. \(pages.lowerBound)–\(pages.upperBound)"
    }
}

extension SuggestionDraft {
    /// Says how many suggestions were not valid cards: "1 suggestion was not a valid card, so was left out." After
    /// a count of the suggestions, it says "2 more were …" instead.
    func unusableText(afterSummary: Bool = false) -> String {
        let subject = afterSummary ? "\(unusable) more" : unusable.counted("suggestion")
        return unusable == 1
            ? "\(subject) was not a valid card, so was left out." : "\(subject) were not valid cards, so were left out."
    }
}
