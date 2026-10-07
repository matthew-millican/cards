import Domain
import Scheduling
import SwiftUI

/// The settings for how long a session is, when a deck looks learnt and when a card counts as a problem.
struct StudyRulesSections: View {
    @Bindable var model: SettingsViewModel

    var body: some View {
        sessionSection
        learntSection
        problemCardSection
    }

    private var sessionSection: some View {
        ScaledSection {
            Stepper("Cards per session: \(model.sessionSize)", value: $model.sessionSize, in: 5...100, step: 5)
            Stepper("New cards at most: \(model.newCardLimit)", value: $model.newCardLimit, in: 0...50, step: 5)
        } header: {
            Text("Study sessions")
        } footer: {
            Text(
                "Cards you are about to forget come first. A deck with an exam date may add new cards to stay on pace.")
        }
    }

    private var learntSection: some View {
        ScaledSection {
            Stepper(
                "At least \(model.learnt.cardsPerOutcome.counted("card")) per outcome",
                value: $model.learnt.cardsPerOutcome,
                in: 1...10)
            Stepper("Recall of at least \(percent(model.learnt.retrievability))", value: recallPercent, in: 70...99)
            Stepper(
                "Each card answered in \(model.learnt.sessionReviews.counted("session"))",
                value: $model.learnt.sessionReviews,
                in: 1...10)
            Stepper(
                "On at least \(model.learnt.reviewDays.counted("different day"))", value: $model.learnt.reviewDays,
                in: 1...5)
        } header: {
            Text("When a deck looks learnt")
        } footer: {
            Text("A deck is suggested as learnt once every one of these holds, and the cards have lasted long gaps.")
        }
    }

    private var problemCardSection: some View {
        ScaledSection {
            Stepper(
                "A leech after \(model.cardHealth.leechLapses) lapses", value: $model.cardHealth.leechLapses, in: 2...10
            )
            Stepper(
                "Often wrong below \(percent(model.cardHealth.poorAccuracy)) right", value: wrongPercent, in: 20...80,
                step: 5)
            Stepper(
                "Judged after \(model.cardHealth.reviewsForAccuracy) reviews",
                value: $model.cardHealth.reviewsForAccuracy,
                in: 3...15)
            Button("Reset These Rules") { model.resetRules() }
        } header: {
            Text("Problem cards")
        } footer: {
            Text("A lapse is a wrong answer after the card had been answered well.")
        }
    }

    private var recallPercent: Binding<Int> {
        Binding(
            get: { Int((model.learnt.retrievability * 100).rounded()) },
            set: { model.learnt.retrievability = Double($0) / 100 })
    }

    private var wrongPercent: Binding<Int> {
        Binding(
            get: { Int((model.cardHealth.poorAccuracy * 100).rounded()) },
            set: { model.cardHealth.poorAccuracy = Double($0) / 100 })
    }

    private func percent(_ value: Double) -> String {
        value.formatted(FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(0)))
    }
}
