import Domain
import SwiftUI

/// What every question screen shares: progress, End Session and the prompt, with the rest below, in the same
/// column as the other pages.
struct QuestionFrame<Content: View>: View {
    let model: StudySessionViewModel
    let question: Question
    /// True once the answer has been given and counted.
    var isAnswered = false
    @ViewBuilder let content: Content

    #if os(iOS)
        @Environment(\.horizontalSizeClass) private var widthClass
        /// On a phone-width screen the answers sit at the bottom, within reach of a thumb.
        private var answersAtBottom: Bool { widthClass == .compact }
    #else
        private let answersAtBottom = false
    #endif

    var body: some View {
        PageColumn(fillsHeight: answersAtBottom) {
            ScaledVStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(position).foregroundStyle(.secondaryText)
                    Spacer()
                    Button("End Session") { Task { await model.endSession() } }
                }
                ProgressView(value: Double(model.answered), total: Double(max(model.totalCards, 1)))
                    .accessibilityLabel("Session progress")
                    .accessibilityValue(position)
            }
            RichText(question.prompt, size: 22)
            if answersAtBottom { Spacer(minLength: 0) }
            content
        }
    }

    private var position: String {
        "Card \(isAnswered ? model.answered : model.answered + 1) of \(model.totalCards)"
    }
}

/// The reference answer (written cards) and explanation, shown once the user has answered.
struct AnswerKey: View {
    let question: Question

    var body: some View {
        ScaledVStack(alignment: .leading, spacing: 16) {
            if case .freeText(let reference) = question.kind { section("Reference answer", reference) }
            if let explanation = question.card.explanation { section("Explanation", explanation) }
            if let source = question.card.source {
                Label("From \(source.citation)", systemImage: "doc.richtext")
                    .scaledFont(.callout).foregroundStyle(.secondaryText)
            }
        }
    }

    private func section(_ title: String, _ text: String) -> some View {
        ScaledVStack(alignment: .leading, spacing: 4) {
            Text(title).scaledFont(.headline).foregroundStyle(.secondaryText).accessibilityAddTraits(.isHeader)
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
            // Once answered the options stay readable, so they are not disabled, which would dim their text.
            if answer == nil { onChoose(option) }
        } label: {
            ScaledHStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(number)").scaledFont(.callout).monospacedDigit().foregroundStyle(.secondaryText)
                RichText(option.text)
                if let verdict = verdict(for: option) {
                    Spacer(minLength: 0)
                    Image(systemName: verdict.symbol).foregroundStyle(verdict.style)
                }
            }
            .scaledPadding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(fill(for: option), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.outline))
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character("\(number)")), modifiers: [])
        .accessibilityRemoveTraits(answer == nil ? [] : .isButton)
        .accessibilityIdentifier("answerOption-\(number)")
        .accessibilityValue(verdict(for: option)?.spoken ?? "")
    }

    /// Once answered, the right option is ticked and a wrong choice crossed, so the result is not told by colour alone.
    private func verdict(for option: ChoiceOption) -> Verdict? {
        guard let answer else { return nil }
        if option.id == question.correctOptionID {
            return Verdict(symbol: "checkmark.circle.fill", style: .success, spoken: "Correct")
        }
        if option.id == answer.chosen {
            return Verdict(symbol: "xmark.circle.fill", style: .danger, spoken: "Your choice, wrong")
        }
        return nil
    }

    private struct Verdict {
        let symbol: String
        let style: ThemeStyle
        let spoken: String
    }

    private func fill(for option: ChoiceOption) -> ThemeStyle {
        guard let answer else { return .surface }
        if option.id == question.correctOptionID { return .successFill }
        if option.id == answer.chosen { return .dangerFill }
        return .pageBackground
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
    /// Opens the card to be made written, when the user takes up the offer.
    let onMakeWritten: (Card) -> Void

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
            if model.offersWrittenVersion { writtenVersionOffer }
            // Apart from the explanation above it, so the explanation reads on its own.
            ContinueButton { model.next() }.scaledPadding(.top, 12)
        }
    }
}

extension ChoiceQuestionView {
    /// After a card has been answered correctly several times running: recalling the answer is the better test.
    fileprivate var writtenVersionOffer: some View {
        ScaledVStack(alignment: .leading, spacing: 8) {
            Label("You know this one well. Try writing the answer instead?", systemImage: "pencil.line")
                .foregroundStyle(.secondaryText)
            FittingStack {
                Button("Make It Written…") { onMakeWritten(question.card) }
                    .accessibilityIdentifier("makeWrittenButton")
                Button("Not Now") { model.declineWrittenVersion() }
                    .accessibilityIdentifier("notNowWrittenButton")
            }
        }
        .scaledPadding(.top, 12)
    }
}

/// A one-line verdict on an answer.
struct ResultLabel: View {
    let outcome: ReviewOutcome

    var body: some View {
        Group {
            switch outcome {
            case .correct: Label("Correct", systemImage: "checkmark.circle.fill").foregroundStyle(.success)
            case .incorrect: Label("Not quite", systemImage: "xmark.circle.fill").foregroundStyle(.danger)
            case .dontKnow:
                Label("No problem. Here is the answer.", systemImage: "lightbulb.fill").foregroundStyle(.highlight)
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
            .buttonStyle(.prominent)
            .accessibilityIdentifier("continueButton")
    }
}
