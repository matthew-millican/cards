public import SwiftUI

/// Session mode: choose what to study, answer one card at a time, then see the results.
public struct StudyView: View {
    @State private var model: StudySessionViewModel
    private let onDone: () -> Void

    @ViewBuilder
    private var phaseView: some View {
        switch model.phase {
        case .setup:
            StudySetupView(model: model)
        case .asking(let question):
            switch question.kind {
            case .multipleChoice: ChoiceQuestionView(model: model, question: question, answer: nil)
            case .freeText: WrittenQuestionView(model: model, question: question).id(question.card.id)
            }
        case .grading(let question, _):
            GradingView(model: model, question: question)
        case .reviewing(let question, let answer):
            ReviewView(model: model, question: question, answer: answer)
        case .revealed(let question, let chosen, let outcome):
            switch question.kind {
            case .multipleChoice: ChoiceQuestionView(model: model, question: question, answer: (chosen, outcome))
            case .freeText: RevealedWrittenView(model: model, question: question)
            }
        case .finished:
            StudySummaryView(model: model, onDone: onDone)
        }
    }

    public init(environment: AppEnvironment, onDone: @escaping () -> Void) {
        _model = State(initialValue: StudySessionViewModel(environment: environment))
        self.onDone = onDone
    }

    public var body: some View {
        phaseView
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle("Study")
            .errorAlert($model.errorMessage)
    }
}

private struct StudySetupView: View {
    @Bindable var model: StudySessionViewModel

    var body: some View {
        Form {
            Section("What to study") {
                Picker("Decks", selection: $model.scope) {
                    Text("All active decks").tag(StudySessionViewModel.Scope.allDecks)
                    if !model.availableDecks.isEmpty {
                        Section("Deck") {
                            ForEach(model.availableDecks) {
                                Text($0.title).tag(StudySessionViewModel.Scope.deck($0.id))
                            }
                        }
                    }
                    if !model.availableTags.isEmpty {
                        Section("Tag") {
                            ForEach(model.availableTags, id: \.self) {
                                Text("#\($0)").tag(StudySessionViewModel.Scope.tag($0))
                            }
                        }
                    }
                }
            }
            Section {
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
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("startSessionButton")
        }
        .formStyle(.grouped)
        .frame(maxWidth: 520)
        .task { await model.loadChoices() }
    }
}

private struct StudySummaryView: View {
    let model: StudySessionViewModel
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: model.results.total == 0 ? "checkmark.circle" : "flag.checkered")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text(model.results.total == 0 ? "Nothing to study right now" : "Session complete")
                .font(.title)
            if model.results.total > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    Label("\(model.results.correct) correct", systemImage: "checkmark.circle").foregroundStyle(.green)
                    Label("\(model.results.incorrect) incorrect", systemImage: "xmark.circle").foregroundStyle(.red)
                    Label("\(model.results.dontKnow) marked \"I don't know\"", systemImage: "questionmark.circle")
                        .foregroundStyle(.orange)
                }
            }
            if let nextDue = model.nextDue {
                Text("Next review: \(nextDue.formatted(date: .abbreviated, time: .omitted))").foregroundStyle(
                    .secondary)
            } else if model.results.total == 0 {
                Text("Add multiple-choice cards to a deck, or come back when cards are due.")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Study Again") { model.restart() }
                Button("Done", action: onDone)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("doneButton")
            }
        }
        .padding(24)
    }
}
