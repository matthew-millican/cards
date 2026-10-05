import Domain
import SwiftUI

/// What every question screen shares: progress, End Session and the prompt, with the rest below.
struct QuestionFrame<Content: View>: View {
    let model: StudySessionViewModel
    let question: Question
    /// True once the answer has been given and counted.
    var isAnswered = false
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            ScaledVStack(alignment: .leading, spacing: 20) {
                FittingStack {
                    Text("Card \(isAnswered ? model.answered : model.answered + 1) of \(model.totalCards)")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("End Session") { Task { await model.endSession() } }
                }
                RichText(question.prompt, size: 22)
                content
            }
            .scaledPadding(24)
            .scaledFrame(maxWidth: 680)
        }
    }
}

/// The reference answer (written cards) and explanation, shown once the user has answered.
struct AnswerKey: View {
    let question: Question

    var body: some View {
        ScaledVStack(alignment: .leading, spacing: 12) {
            if case .freeText(let reference) = question.kind { section("Reference answer", reference) }
            if let explanation = question.card.explanation { section("Explanation", explanation) }
        }
    }

    private func section(_ title: String, _ text: String) -> some View {
        ScaledVStack(alignment: .leading, spacing: 4) {
            Text(title).scaledFont(.subheadline).foregroundStyle(.secondary)
            RichText(text, size: 16)
        }
    }
}

/// The options of a multiple-choice card, answerable with the number keys. Once answered, the right one turns green
/// and a wrong choice red.
struct OptionList: View {
    let question: Question
    /// What the user answered; nil while the question is still open.
    let answer: (chosen: UUID?, outcome: ReviewOutcome)?
    let onChoose: (ChoiceOption) -> Void

    var body: some View {
        ScaledVStack(spacing: 10) {
            ForEach(Array(question.options.enumerated()), id: \.element.id) { index, option in
                optionButton(option, number: index + 1)
            }
        }
    }

    private func optionButton(_ option: ChoiceOption, number: Int) -> some View {
        Button {
            onChoose(option)
        } label: {
            ScaledHStack(alignment: .top, spacing: 12) {
                Text("\(number)").scaledFont(.callout).monospacedDigit().foregroundStyle(.secondary)
                RichText(option.text)
                if let verdict = verdict(for: option) {
                    Spacer(minLength: 0)
                    Image(systemName: verdict.symbol).foregroundStyle(verdict.color)
                }
            }
            .scaledPadding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color(for: option), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: [])
        .disabled(answer != nil)
        .accessibilityIdentifier("answerOption-\(number)")
        .accessibilityValue(verdict(for: option)?.spoken ?? "")
    }

    /// Once answered, the right option is ticked and a wrong choice crossed, so the result is not told by colour alone.
    private func verdict(for option: ChoiceOption) -> Verdict? {
        guard let answer else { return nil }
        if option.id == question.correctOptionID {
            return Verdict(symbol: "checkmark.circle.fill", color: .green, spoken: "Correct")
        }
        if option.id == answer.chosen {
            return Verdict(symbol: "xmark.circle.fill", color: .red, spoken: "Your choice, wrong")
        }
        return nil
    }

    private struct Verdict {
        let symbol: String
        let color: Color
        let spoken: String
    }

    private func color(for option: ChoiceOption) -> Color {
        guard let answer else { return .secondary.opacity(0.12) }
        if option.id == question.correctOptionID { return .green.opacity(0.3) }
        if option.id == answer.chosen { return .red.opacity(0.3) }
        return .secondary.opacity(0.06)
    }
}

/// "I don't know", also on the 0 key.
struct DontKnowButton: View {
    let action: () -> Void

    var body: some View {
        Button("I don't know", action: action)
            .keyboardShortcut("0", modifiers: [])
            .accessibilityIdentifier("dontKnowButton")
            .help("Shortcut: 0")
    }
}

/// A multiple-choice card: the options, then, once answered, the result and explanation.
struct ChoiceQuestionView: View {
    let model: StudySessionViewModel
    let question: Question
    /// What the user answered; nil while the question is still open.
    let answer: (chosen: UUID?, outcome: ReviewOutcome)?

    var body: some View {
        QuestionFrame(model: model, question: question, isAnswered: answer != nil) {
            OptionList(question: question, answer: answer) { option in Task { await model.choose(option) } }
            if let answer { result(for: answer.outcome) } else { DontKnowButton { Task { await model.dontKnow() } } }
        }
    }

    private func result(for outcome: ReviewOutcome) -> some View {
        ScaledVStack(alignment: .leading, spacing: 12) {
            ResultLabel(outcome: outcome)
            AnswerKey(question: question)
            ContinueButton { model.next() }
        }
    }
}

/// A one-line verdict on an answer.
struct ResultLabel: View {
    let outcome: ReviewOutcome

    var body: some View {
        Group {
            switch outcome {
            case .correct: Label("Correct", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            case .incorrect: Label("Not quite", systemImage: "xmark.circle.fill").foregroundStyle(.red)
            case .dontKnow:
                Label("No problem. Here is the answer.", systemImage: "lightbulb.fill").foregroundStyle(.orange)
            }
        }
        .scaledFont(.headline)
    }
}

struct ContinueButton: View {
    let action: () -> Void

    var body: some View {
        Button("Continue", action: action)
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("continueButton")
    }
}
