import Domain
import Scheduling
import SwiftUI

extension CardHealth.Concern {
    var title: String {
        switch self {
        case .leech: "Keeps being forgotten"
        case .poorAccuracy: "Often wrong"
        case .trapOption: "One option keeps being chosen"
        case .repeatedMistake: "The same mistake again and again"
        }
    }
}

extension CardHealth {
    var adviceText: String {
        switch advice {
        case .rewrite:
            """
            Mostly wrong answers. The wording may be misleading or ambiguous, so try rewording the question or its \
            options.
            """
        case .explainOrSplit:
            """
            Mostly “I don't know”. The card may be hard, or not taught yet. Add or improve the explanation, split it \
            into easier cards, or revisit the source material.
            """
        case .checkOption:
            """
            One wrong option is chosen again and again. Check that it really is wrong, and that the right answer is \
            clearly better.
            """
        }
    }
}

/// A problem card in a list: its question and why it was flagged.
struct NeedsAttentionRow: View {
    let health: CardHealth

    var body: some View {
        ScaledVStack(alignment: .leading, spacing: 4) {
            RichText(health.card.content.prompt, size: 15)
            Text(health.concerns.map(\.title).joined(separator: " · ")).scaledFont(.caption).foregroundStyle(.warning)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The evidence for one problem card, and the ways to deal with it.
struct CardHealthDetailView: View {
    private static let valueTextSize: CGFloat = 13

    @State private var model: CardHealthViewModel
    @State private var isEditing = false
    @State private var isRewriting = false
    @Environment(\.dismiss) private var dismiss

    private let environment: AppEnvironment
    private let changes: ChangeTracker

    init(health: CardHealth, deck: Deck, environment: AppEnvironment, changes: ChangeTracker) {
        self.environment = environment
        self.changes = changes
        _model = State(
            initialValue: CardHealthViewModel(health: health, deck: deck, environment: environment, changes: changes))
    }

    var body: some View {
        NavigationStack {
            Form {
                ScaledSection("Card") { RichText(model.health.card.content.prompt, size: 16) }
                ScaledSection("What is happening") {
                    ForEach(model.health.concerns, id: \.self) {
                        Label($0.title, systemImage: "exclamationmark.triangle")
                    }
                }
                evidence
                ScaledSection("Suggestion") { Text(model.health.adviceText) }
                ScaledSection {
                    Button("Suggest a Rewrite…") { isRewriting = true }
                    Button("Edit Card…") { isEditing = true }
                    Button("Suspend Card") { Task { await model.suspend() } }
                    Button("Dismiss") { model.dismiss() }
                } footer: {
                    Text("Dismissed cards come back if they are answered badly again.")
                }
            }
            .formStyle(.grouped)
            .background(.pageBackground)
            .themedToolbar()
            .navigationTitle("Needs attention")
            .toolbar { ToolbarItem(placement: .confirmationAction) { ToolbarButton("Done") { dismiss() } } }
            .onChange(of: model.isHandled) { _, handled in if handled { dismiss() } }
            .sheet(isPresented: $isRewriting) {
                CardRewriteView(
                    health: model.health, deck: model.deck, environment: environment, changes: changes,
                    onApplied: { dismiss() }
                )
                .themedSheet()
            }
            .sheet(isPresented: $isEditing) {
                CardEditorView(deck: model.deck, card: model.health.card, environment: environment, changes: changes)
                    .themedSheet()
            }
            .errorAlert($model.errorMessage)
        }
        #if os(macOS)
            .sheetSized(minWidth: 480)
        #endif
    }

    private var evidence: some View {
        let health = model.health
        let percent = FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(0))
        return ScaledSection("Evidence") {
            LabeledContent("Reviews", value: "\(health.reviews)")
            LabeledContent("Right in the last reviews", value: health.accuracy.formatted(percent))
            LabeledContent("Lapses", value: "\(health.lapses)")
            LabeledContent("“I don't know”", value: health.dontKnowShare.formatted(percent))
            LabeledContent(
                "Average time",
                value: Duration.seconds(health.averageSeconds).formatted(
                    .units(allowed: [.seconds], width: .abbreviated)))
            if let option = health.commonWrongOption {
                // Laid out by hand: the label on the left, and the card text on the right at the other values' size.
                ScaledHStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("Wrong answer chosen most")
                    Spacer(minLength: 0)
                    RichText(option.text, size: Self.valueTextSize)
                }
                .accessibilityElement(children: .combine)
            }
            if let point = health.commonMissedPoint { LabeledContent("Point missed most", value: point) }
        }
    }
}

/// The problem cards in every deck, so the user can see where to spend effort.
struct NeedsAttentionView: View {
    private struct Selection: Identifiable {
        let health: CardHealth
        let deck: Deck
        var id: UUID { health.id }
    }

    @State private var model: NeedsAttentionViewModel
    @State private var selection: Selection?
    @Environment(\.dismiss) private var dismiss

    private let environment: AppEnvironment
    private let changes: ChangeTracker

    init(environment: AppEnvironment, changes: ChangeTracker) {
        self.environment = environment
        self.changes = changes
        _model = State(initialValue: NeedsAttentionViewModel(environment: environment))
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.groups.isEmpty {
                    ContentUnavailableView(
                        "Nothing needs attention", systemImage: "checkmark.seal",
                        description: Text("Cards that keep being answered badly will show up here."))
                } else {
                    List {
                        ForEach(model.groups) { group in
                            ScaledSection(group.deck.title) {
                                ForEach(group.cards) { health in
                                    Button {
                                        selection = Selection(health: health, deck: group.deck)
                                    } label: {
                                        NeedsAttentionRow(health: health).frame(
                                            maxWidth: .infinity, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .background(.pageBackground)
            .themedToolbar()
            .navigationTitle("Needs attention")
            .toolbar { ToolbarItem(placement: .confirmationAction) { ToolbarButton("Done") { dismiss() } } }
            .task(id: changes.revision) { await model.load() }
            .sheet(item: $selection) { selected in
                CardHealthDetailView(
                    health: selected.health, deck: selected.deck, environment: environment, changes: changes
                )
                .themedSheet()
            }
            .errorAlert($model.errorMessage)
        }
        #if os(macOS)
            .sheetSized(minWidth: 480)
        #endif
    }
}
