public import Domain
public import SwiftUI

/// Session mode: choose what to study, answer one card at a time, then see the results.
public struct StudyView: View {
    @State private var model: StudySessionViewModel
    /// A card the user chose to make written, open in the editor.
    @State private var makingWritten: Card?
    private let environment: AppEnvironment
    private let changes: ChangeTracker
    /// True when the scope was chosen before the session opened, so it starts without asking.
    private let startsAtOnce: Bool
    private let onDone: () -> Void

    @ViewBuilder
    private var phaseView: some View {
        switch model.phase {
        case .setup:
            StudySetupView(model: model)
        case .asking(let question):
            switch question.kind {
            case .multipleChoice:
                ChoiceQuestionView(model: model, question: question, answer: nil) { makingWritten = $0 }
            case .freeText: WrittenQuestionView(model: model, question: question).id(question.card.id)
            }
        case .grading(let question, _):
            GradingView(model: model, question: question)
        case .reviewing(let question, let answer):
            ReviewView(model: model, question: question, answer: answer)
        case .revealed(let question, let chosen, let outcome):
            switch question.kind {
            case .multipleChoice:
                ChoiceQuestionView(model: model, question: question, answer: (chosen, outcome)) { makingWritten = $0 }
            case .freeText: RevealedWrittenView(model: model, question: question)
            }
        case .finished:
            StudySummaryView(model: model, onDone: onDone)
        }
    }

    /// Pass a `scope` to start studying it at once, or nil to let the user choose. Practice goes through every card
    /// in the scope and saves nothing.
    public init(
        environment: AppEnvironment, changes: ChangeTracker, scope: StudyScope?, isPractice: Bool = false,
        onDone: @escaping () -> Void
    ) {
        self.environment = environment
        self.changes = changes
        let model = StudySessionViewModel(environment: environment)
        if let scope { model.scope = scope }
        model.isPractice = isPractice
        _model = State(initialValue: model)
        startsAtOnce = scope != nil
        self.onDone = onDone
    }

    public var body: some View {
        phaseView
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(model.isPractice ? "Practice" : "Study")
            #if os(iOS)
                // A session ends with End Session; going back would leave it running out of sight. Before it starts,
                // Back leaves "What to study" without starting one.
                .navigationBarBackButtonHidden()
                .toolbar {
                    if model.phase == .setup {
                        ToolbarItem(placement: .navigation) {
                            // The same chevron as the Back button elsewhere in the app.
                            Button("Back", systemImage: "chevron.left", action: onDone)
                            .labelStyle(.iconOnly)
                            // In the text colour, as the system's own Back button is, not the accent colour.
                            .buttonStyle(.plain)
                            .foregroundStyle(.primaryText)
                            .accessibilityIdentifier("cancelStudyButton")
                        }
                    }
                }
            #endif
            .task { if startsAtOnce { await model.start() } }
            .sheet(item: $makingWritten) { card in
                if let deck = model.deck(of: card) {
                    CardEditorView(writtenVersionOf: card, deck: deck, environment: environment, changes: changes) {
                        model.writtenVersionMade()
                    }
                    .themedSheet()
                }
            }
            .errorAlert($model.errorMessage)
    }
}

private struct StudySetupView: View {
    @Bindable var model: StudySessionViewModel

    var body: some View {
        Form {
            ScaledSection("What to study") {
                ScopePicker(scope: $model.scope, decks: model.availableDecks)
            }
            ScaledSection {
                Stepper("Cards per session: \(model.sessionSize)", value: $model.sessionSize, in: 5...100, step: 5)
                Stepper("New cards at most: \(model.newCardLimit)", value: $model.newCardLimit, in: 0...50, step: 5)
            } footer: {
                Text(
                    """
                    Cards you are about to forget come first. Written answers are graded by AI, which needs an API \
                    key in Settings.
                    """)
            }
            Button("Start Studying") { Task { await model.start() } }
                .buttonStyle(.prominent)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("startSessionButton")
        }
        .formStyle(.grouped)
        .background(.pageBackground)
        .scaledFrame(maxWidth: 520)
        .task { await model.loadChoices() }
    }
}

private struct StudySummaryView: View {
    /// The size of the symbol at the top, before the text size is applied.
    private static let symbolSize: CGFloat = 48

    let model: StudySessionViewModel
    let onDone: () -> Void
    @Environment(\.textScale) private var textScale

    var body: some View {
        ScaledVStack(spacing: 20) {
            Image(systemName: model.results.total == 0 ? "checkmark.circle" : "flag.checkered")
                .accessibilityHidden(true)
                .font(.system(size: Self.symbolSize * textScale))
                .foregroundStyle(.secondaryText)
            Text(title).scaledFont(.title)
            if model.results.total > 0 {
                // Only what happened: a red "0 incorrect" reads as a problem when there was none.
                ScaledVStack(alignment: .leading, spacing: 6) {
                    if model.results.correct > 0 {
                        Label("\(model.results.correct) correct", systemImage: "checkmark.circle")
                            .foregroundStyle(.success)
                    }
                    if model.results.incorrect > 0 {
                        Label("\(model.results.incorrect) incorrect", systemImage: "xmark.circle")
                            .foregroundStyle(.danger)
                    }
                    if model.results.dontKnow > 0 {
                        Label("\(model.results.dontKnow) marked \"I don't know\"", systemImage: "questionmark.circle")
                            .foregroundStyle(.warning)
                    }
                }
                .scaledFont(.title3)
            }
            if model.isPractice {
                Text("Practice doesn't change when cards are next due.").foregroundStyle(.secondaryText)
            } else if let nextDue = model.nextDue {
                Text("Next review: \(nextDue.formatted(date: .abbreviated, time: .omitted))")
                    .foregroundStyle(.secondaryText)
            } else if model.results.total == 0 {
                Text("Add cards to a deck, or come back when cards are due.")
                    .foregroundStyle(.secondaryText)
            }
            // Done first, and the way to go again well apart beneath it, so neither is tapped by mistake.
            ScaledVStack(spacing: 20) {
                Button("Done", action: onDone)
                    .buttonStyle(.prominent)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("doneButton")
                if model.isPractice {
                    Button("Practise Again") { Task { await model.start() } }
                } else {
                    Button("Study Again") { model.restart() }
                }
            }
            .scaledPadding(.top, 8)
        }
        .scaledPadding(24)
    }

    private var title: String {
        if model.results.total == 0 { return "Nothing to study right now" }
        return model.isPractice ? "Practice complete" : "Session complete"
    }
}
