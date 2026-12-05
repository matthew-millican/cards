import Domain
import SwiftUI

/// A written card, before the user has answered.
struct WrittenQuestionView: View {
    let model: StudySessionViewModel
    let question: Question
    @State private var text = ""

    var body: some View {
        QuestionFrame(model: model, question: question) {
            MathTextEditor(
                title: "Your answer", text: $text, prompt: "Type your answer", minHeight: 110, isCardText: false)
            FittingStack {
                Button("Submit Answer") { Task { await model.submitAnswer(text) } }
                    .keyboardShortcut(.return, modifiers: .command)
                    .buttonStyle(.prominent)
                    .disabled(text.isBlank)
                    .accessibilityIdentifier("submitAnswerButton")
                Button("I don't know") { Task { await model.dontKnow() } }
                    .keyboardShortcut("0", modifiers: .command)
                    .accessibilityIdentifier("dontKnowButton")
                    .help("Shortcut: ⌘0")
            }
        }
    }
}

struct GradingView: View {
    let model: StudySessionViewModel
    let question: Question

    var body: some View {
        QuestionFrame(model: model, question: question) {
            ScaledHStack(spacing: 12) {
                ProgressView()
                Text("Grading your answer…").foregroundStyle(.secondaryText)
            }
            .accessibilityIdentifier("gradingProgress")
        }
    }
}

/// A written answer after grading: the grade with an option to disagree, or, if grading failed, a way to judge it
/// yourself.
struct ReviewView: View {
    let model: StudySessionViewModel
    let question: Question
    let answer: WrittenAnswer

    var body: some View {
        QuestionFrame(model: model, question: question) {
            switch answer {
            case .graded(let text, let grade): graded(grade, text: text)
            case .ungraded(let text, let problem): ungraded(problem, text: text)
            }
        }
    }

    private func graded(_ grade: Grade, text: String) -> some View {
        let rating = Rating(score: grade.score)
        return ScaledVStack(alignment: .leading, spacing: 20) {
            ScaledHStack(spacing: 10) {
                Text("\(Int((grade.score * 100).rounded()))%").scaledFont(.title, weight: .bold).monospacedDigit()
                Text(rating.verdict).scaledFont(.headline).foregroundStyle(.secondaryText)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("gradeScore")
            RichText(grade.feedback, size: 16)
            PointList(
                title: "You covered", points: grade.matchedPoints, systemImage: "checkmark.circle", color: .success)
            PointList(title: "You missed", points: grade.missingPoints, systemImage: "xmark.circle", color: .warning)
            AnswerKey(question: question)
            YourAnswer(text: text)
            // The space above is the row's, so the buttons in it stay level.
            FittingStack {
                ContinueButton { Task { await model.accept() } }
                if rating >= .good {
                    Button("I got this wrong") { Task { await model.markWrong() } }
                        .accessibilityIdentifier("overrideButton")
                }
            }.scaledPadding(.top, 12)
        }
    }

    private func ungraded(_ problem: String, text: String) -> some View {
        ScaledVStack(alignment: .leading, spacing: 20) {
            Label(problem, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.warning)
                .accessibilityIdentifier("gradingProblem")
            AnswerKey(question: question)
            // Open, as judging the answer means reading it again.
            YourAnswer(text: text, isExpanded: true)
            Text("How did you do?").scaledFont(.headline)
            FittingStack {
                Button("I got it") { Task { await model.selfGrade(.good) } }
                    .accessibilityIdentifier("selfGradeGood")
                Button("Partly") { Task { await model.selfGrade(.hard) } }
                    .accessibilityIdentifier("selfGradePartly")
                Button("I got it wrong") { Task { await model.selfGrade(.again) } }
                    .accessibilityIdentifier("selfGradeWrong")
            }
            Button("Try Grading Again") { Task { await model.regrade() } }
                .accessibilityIdentifier("tryAgainButton")
        }
    }
}

/// A written card after "I don't know".
struct RevealedWrittenView: View {
    let model: StudySessionViewModel
    let question: Question

    var body: some View {
        QuestionFrame(model: model, question: question, isAnswered: true) {
            ResultLabel(outcome: .dontKnow)
            AnswerKey(question: question)
            ContinueButton { model.next() }.scaledPadding(.top, 12)
        }
    }
}

/// What the user wrote, folded away until asked for.
private struct YourAnswer: View {
    let text: String
    @State var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            RichText(text, size: 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .scaledPadding(.top, 4)
        } label: {
            label
        }
        .accessibilityIdentifier("yourAnswer")
    }

    private var label: some View {
        let title = Text("Your answer").scaledFont(.headline).foregroundStyle(.secondaryText)
        #if os(macOS)
            // On the Mac only a disclosure group's arrow opens it; the title should too, as it does on iOS.
            return Button {
                withAnimation { isExpanded.toggle() }
            } label: {
                title
            }
            .buttonStyle(.plain)
        #else
            return title
        #endif
    }
}

private struct PointList: View {
    let title: String
    let points: [String]
    let systemImage: String
    let color: ThemeStyle

    var body: some View {
        if !points.isEmpty {
            ScaledVStack(alignment: .leading, spacing: 4) {
                Text(title).scaledFont(.headline).foregroundStyle(.secondaryText).accessibilityAddTraits(.isHeader)
                // By position: the grader can list the same point twice.
                ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                    Label {
                        RichText(point, size: 15)
                    } icon: {
                        Image(systemName: systemImage).foregroundStyle(color)
                    }
                }
            }
        }
    }
}

extension Rating {
    fileprivate var verdict: String {
        switch self {
        case .again: "Not quite"
        case .hard: "Partly right"
        case .good: "Good answer"
        case .easy: "Excellent"
        }
    }
}
