import Domain
import SwiftUI

/// The card of a tapped ambient notification, on the iPad and iPhone: the question with its options, then the result
/// and explanation, as in a study session.
struct AmbientQuestionView: View {
    let model: AmbientViewModel
    let onDone: () -> Void

    var body: some View {
        PageColumn {
            switch model.phase {
            case .idle:
                EmptyView()
            case .asking(let question):
                RichText(question.prompt, size: 22)
                OptionList(question: question, answer: nil) { option in Task { await model.choose(option) } }
                DontKnowButton { Task { await model.dontKnow() } }
                LeaveOutOfAmbientButton(model: model, then: onDone)
            case .revealed(let question, let chosen, let outcome):
                RichText(question.prompt, size: 22)
                OptionList(question: question, answer: (chosen, outcome)) { _ in }
                ResultLabel(outcome: outcome)
                AnswerKey(question: question)
                Button("Done", action: onDone)
                    .buttonStyle(.prominent)
                    .accessibilityIdentifier("doneButton")
            }
        }
    }
}

/// Leaves the card on screen out of ambient mode, for a card that needs working through in a study session.
struct LeaveOutOfAmbientButton: View {
    let model: AmbientViewModel
    var then: () -> Void = {}

    var body: some View {
        Button("Don't Show in Ambient Mode") {
            Task {
                await model.leaveOutOfAmbient()
                then()
            }
        }
        .help("Leave this card to study sessions. You can turn it back on in the card editor.")
        .accessibilityIdentifier("leaveOutOfAmbientButton")
    }
}
