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
