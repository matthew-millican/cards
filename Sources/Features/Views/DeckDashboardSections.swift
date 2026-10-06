import Domain
import Scheduling
import SwiftUI

/// The deck's problem cards, each opening its evidence.
struct NeedsAttentionSection: View {
    let items: [CardHealth]
    let onSelect: (CardHealth) -> Void

    var body: some View {
        ScaledSection {
            // Identified apart from the same cards in the deck's Cards section: rows sharing an id in one list are
            // drawn with each other's content.
            ForEach(items, id: \.attentionRowID) { health in
                Button {
                    onSelect(health)
                } label: {
                    NeedsAttentionRow(health: health).frame(maxWidth: .infinity, alignment: .leading).contentShape(
                        Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("Needs attention")
        } footer: {
            Text("Cards that keep being answered badly. Open one to see why and what to do.")
        }
    }
}

extension CardHealth {
    fileprivate var attentionRowID: String { "attention-\(id)" }
}

/// Shown once the exam date has passed and the deck is still active.
struct ExamPassedSection: View {
    let onComplete: () -> Void
    let onSetDate: () -> Void

    var body: some View {
        ScaledSection {
            Label("The exam date has passed", systemImage: "calendar.badge.exclamationmark").foregroundStyle(.warning)
            Text("Cards are scheduled normally again. Mark the deck completed, or set a new exam date.")
                .scaledFont(.callout).foregroundStyle(.secondaryText)
            FittingStack {
                Button("Mark Completed", action: onComplete)
                Button("Set a New Date", action: onSetDate)
            }
        }
    }
}

/// Whether the deck is on course for its exam.
struct ExamSection: View {
    let outlook: ExamOutlook

    var body: some View {
        ScaledSection("Exam") {
            if outlook.isOnTrack {
                Label("On track", systemImage: "checkmark.circle.fill").foregroundStyle(.success)
            } else {
                Label("Behind", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.warning)
            }
            if let recall = outlook.predictedRecall {
                LabeledContent("Expected recall on the day") {
                    Text(recall, format: .percent.precision(.fractionLength(0)))
                }
            }
            if outlook.notStarted > 0 {
                Text(
                    """
                    \(outlook.notStarted) cards not started yet. Starting about \(outlook.newCardsPerDay) a day \
                    keeps them on pace.
                    """
                ).scaledFont(.callout).foregroundStyle(.secondaryText)
            }
        }
    }
}

/// Offered when every sign says the deck is learnt.
struct LearntSection: View {
    let onComplete: () -> Void
    let onNotYet: () -> Void

    var body: some View {
        ScaledSection {
            Label("This deck looks learnt", systemImage: "checkmark.seal.fill").foregroundStyle(.success)
            Text(
                """
                Every outcome has enough cards and is still remembered, most cards have lasted long gaps, and each \
                card has been answered correctly in recent sessions.
                """
            ).scaledFont(.callout).foregroundStyle(.secondaryText)
            FittingStack {
                Button("Mark Completed", action: onComplete)
                Button("Not Yet", action: onNotYet)
            }
        }
    }
}
