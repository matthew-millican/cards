public import SwiftUI

/// The card ambient mode shows: answer with a click or the number keys, see the answer, and it goes away by itself.
public struct AmbientCardView: View {
    /// How long a card waits for an answer before it goes away.
    private static let unansweredTimeout = Duration.seconds(90)
    /// How long the answer stays on screen, whatever was answered: long enough to read the explanation.
    private static let answerTime = Duration.seconds(15)

    /// The width the card is laid out at, before the text size is applied.
    private static let width: CGFloat = 420

    let model: AmbientViewModel
    let appearance: AppearanceModel
    /// When the card on screen appeared or was answered, for the countdown until it goes away.
    @State private var phaseStart = Date.now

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
                FittingStack {
                    DontKnowButton { Task { await model.dontKnow() } }
                    Button("Later") { model.later() }
                        .help("Hide this card until the other cards have had a turn")
                    LeaveOutOfAmbientButton(model: model)
                }
                if model.suggestsLeavingOut {
                    Text("You've put this off a few times. Leave it to study sessions?")
                        .scaledFont(.callout).foregroundStyle(.secondaryText)
                }
                if let message = model.errorMessage { Text(message).foregroundStyle(.danger) }
                // The panel never takes the keyboard by itself, so the keys work only after a click.
                Text("Click the card, then press 1–\(question.options.count) to answer, or 0 for I don't know.")
                    .scaledFont(.callout).foregroundStyle(.secondaryText)
            case .revealed(let question, let chosen, let outcome):
                header
                RichText(question.prompt, size: 16)
                OptionList(question: question, answer: (chosen, outcome)) { _ in }
                ResultLabel(outcome: outcome)
                AnswerKey(question: question)
            }
            if let timeout { countdown(timeout) }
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

    /// How long the card on screen stays before it goes away by itself. Nil when there is none.
    private var timeout: Duration? {
        switch model.phase {
        case .idle: nil
        case .asking: Self.unansweredTimeout
        case .revealed: Self.answerTime
        }
    }

    /// A thin line that empties as the card's time runs out.
    private func countdown(_ timeout: Duration) -> some View {
        TimelineView(.periodic(from: phaseStart, by: 1)) { context in
            let elapsed = context.date.timeIntervalSince(phaseStart)
            ProgressView(value: max(0, 1 - elapsed / Double(timeout.components.seconds)))
        }
        .accessibilityHidden(true)
    }

    private func dismissAfterTimeout() async {
        guard let timeout else { return }
        phaseStart = .now
        try? await Task.sleep(for: timeout)
        if !Task.isCancelled { model.dismiss() }
    }
}
