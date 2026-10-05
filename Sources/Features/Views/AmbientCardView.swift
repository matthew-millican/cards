public import SwiftUI

/// The card ambient mode shows: answer with a click or the number keys, see the answer, and it goes away by itself.
public struct AmbientCardView: View {
    /// How long a card waits for an answer before it goes away.
    private static let unansweredTimeout = Duration.seconds(90)
    /// How long the answer stays on screen. "I don't know" stays longer, because the answer is what was wanted.
    private static let answerTime = Duration.seconds(6)
    private static let dontKnowAnswerTime = Duration.seconds(15)

    /// The width the card is laid out at, before the text size is applied.
    private static let width: CGFloat = 420

    let model: AmbientViewModel
    let appearance: AppearanceModel

    public init(model: AmbientViewModel, appearance: AppearanceModel) {
        self.model = model
        self.appearance = appearance
    }

    public var body: some View {
        ScaledVStack(alignment: .leading, spacing: 12) {
            switch model.phase {
            case .idle:
                EmptyView()
            case .asking(let question):
                header
                RichText(question.prompt, size: 16)
                OptionList(question: question, answer: nil) { option in Task { await model.choose(option) } }
                DontKnowButton { Task { await model.dontKnow() } }
                if let message = model.errorMessage { Text(message).foregroundStyle(.danger) }
            case .revealed(let question, let chosen, let outcome):
                header
                RichText(question.prompt, size: 16)
                OptionList(question: question, answer: (chosen, outcome)) { _ in }
                ResultLabel(outcome: outcome)
                AnswerKey(question: question)
            }
        }
        .scaledPadding(16)
        .scaledFrame(minWidth: Self.width, maxWidth: Self.width)
        .background(.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.divider))
        .task(id: model.phase) { await dismissAfterTimeout() }
        .styled(by: appearance)
    }

    private var header: some View {
        HStack {
            Label("Quick question", systemImage: "rectangle.stack").foregroundStyle(.secondaryText)
            Spacer()
            Button("Dismiss", systemImage: "xmark") { model.dismiss() }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
        }
    }

    private func dismissAfterTimeout() async {
        let timeout: Duration
        switch model.phase {
        case .idle: return
        case .asking: timeout = Self.unansweredTimeout
        case .revealed(_, _, let outcome): timeout = outcome == .dontKnow ? Self.dontKnowAnswerTime : Self.answerTime
        }
        try? await Task.sleep(for: timeout)
        if !Task.isCancelled { model.dismiss() }
    }
}
