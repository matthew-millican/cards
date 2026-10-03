import Domain
import SwiftUI

/// One multiple-choice card: the question and options, then, once answered, the result and explanation.
struct QuestionView: View {
    let model: StudySessionViewModel
    let question: Question
    /// What the user answered; nil while the question is still open.
    let answer: (chosen: UUID?, outcome: ReviewOutcome)?

    private var position: Int { answer == nil ? model.answered + 1 : model.answered }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("Card \(position) of \(model.totalCards)").foregroundStyle(.secondary)
                    Spacer()
                    Button("End Session") { model.finish() }
                }
                RichText(question.prompt, size: 22)
                VStack(spacing: 10) {
                    ForEach(Array(question.options.enumerated()), id: \.element.id) { index, option in
                        optionButton(option, number: index + 1)
                    }
                }
                if let answer { result(for: answer.outcome) } else { dontKnowButton }
            }
            .padding(24)
            .frame(maxWidth: 680)
        }
    }

    private func optionButton(_ option: ChoiceOption, number: Int) -> some View {
        Button {
            Task { await model.choose(option) }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Text("\(number)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                RichText(option.text)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color(for: option), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: [])
        .disabled(answer != nil)
        .accessibilityIdentifier("answerOption-\(number)")
    }

    private func color(for option: ChoiceOption) -> Color {
        guard let answer else { return .secondary.opacity(0.12) }
        if option.id == question.correctOptionID { return .green.opacity(0.3) }
        if option.id == answer.chosen { return .red.opacity(0.3) }
        return .secondary.opacity(0.06)
    }

    private var dontKnowButton: some View {
        Button("I don't know") { Task { await model.dontKnow() } }
            .keyboardShortcut("0", modifiers: [])
            .accessibilityIdentifier("dontKnowButton")
            .help("Shortcut: 0")
    }

    private func result(for outcome: ReviewOutcome) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            switch outcome {
            case .correct: Label("Correct", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .incorrect: Label("Not quite", systemImage: "xmark.circle.fill").foregroundStyle(.red)
            case .dontKnow:
                Label("No problem. Here is the answer.", systemImage: "lightbulb.fill").foregroundStyle(.orange)
            }
            if let explanation = question.card.explanation { RichText(explanation, size: 16) }
            Button("Continue") { model.next() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("continueButton")
        }
        .font(.headline)
    }
}
