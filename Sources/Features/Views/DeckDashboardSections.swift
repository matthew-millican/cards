import Domain
import Scheduling
import SwiftUI

/// The top of a deck's page: its status, exam countdown and tags, and the ways to study it.
struct DeckHeaderSection: View {
    let deck: Deck
    let now: Date
    /// What a session would start with. Nil when the deck is not studied, as only active decks are.
    let ready: StudyQueue.Ready?
    let canPractise: Bool
    let onStudy: () -> Void
    let onPractise: () -> Void

    var body: some View {
        ScaledSection {
            ScaledVStack(alignment: .leading, spacing: 8) {
                FittingStack(spacing: 12) {
                    StatusBadge(status: deck.status)
                    if let days = deck.daysUntilExam(now: now) { ExamBadge(days: days) }
                }
                if !deck.tags.isEmpty { TagList(tags: deck.tags) }
                if let ready {
                    // Practise sits at the far end of the row; when the row does not fit, all three stack.
                    ViewThatFits(in: .horizontal) {
                        ScaledHStack(spacing: 12) {
                            studyActions(ready)
                            Spacer(minLength: 0)
                            practiseButton
                        }
                        ScaledVStack(alignment: .leading, spacing: 12) {
                            studyActions(ready)
                            practiseButton
                        }
                    }
                }
                if let completedAt = deck.completedAt, deck.status == .completed {
                    Text("Completed \(completedAt.formatted(date: .abbreviated, time: .omitted))")
                        .scaledFont(.caption).foregroundStyle(.secondaryText)
                }
            }
        }
    }

    @ViewBuilder
    private func studyActions(_ ready: StudyQueue.Ready) -> some View {
        Button("Study This Deck", action: onStudy)
            .buttonStyle(.prominent)
            .disabled(ready.total == 0)
            .accessibilityIdentifier("studyDeckButton")
        Text(ready.summary).foregroundStyle(.secondaryText)
    }

    private var practiseButton: some View {
        Button("Practise All Cards", action: onPractise)
            .disabled(!canPractise)
            .help("Go through every card, due or not. Practice changes no schedule.")
            .accessibilityIdentifier("practiseButton")
    }
}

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
