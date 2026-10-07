import Domain
import Scheduling
import SwiftUI

/// The top of a deck's page: its title, what it holds, its status and exam countdown, and its tags.
struct DeckHeader: View {
    let deck: Deck
    let cardCount: Int
    let now: Date

    var body: some View {
        PageHeader(title: deck.title) {
            FittingStack(spacing: 12) {
                Text(summary)
                StatusBadge(status: deck.status)
                if let days = deck.daysUntilExam(now: now) { ExamBadge(days: days) }
            }
            if !deck.tags.isEmpty { TagList(tags: deck.tags) }
        }
    }

    private var summary: String {
        let cards = cardCount == 1 ? "1 card" : "\(cardCount) cards"
        switch deck.outcomes.count {
        case 0: return cards
        case 1: return "\(cards) · 1 outcome"
        case let count: return "\(cards) · \(count) outcomes"
        }
    }
}

/// What a session of the deck would study, with Study and Practise.
struct DeckStudyPanel: View {
    let ready: StudyQueue.Ready
    let canPractise: Bool
    let onStudy: () -> Void
    let onPractise: () -> Void

    var body: some View {
        ReadyPanel(ready: ready) {
            Button("Practise All Cards", action: onPractise)
                .disabled(!canPractise)
                .help("Go through every card, due or not. Practice changes no schedule.")
                .accessibilityIdentifier("practiseButton")
            Button("Study This Deck", action: onStudy)
                .buttonStyle(.prominent)
                .disabled(ready.total == 0)
                .accessibilityIdentifier("studyDeckButton")
        }
    }
}

/// Suggested cards from a PDF that have not been reviewed yet.
struct SuggestionsWaitingPanel: View {
    let count: Int
    let onReview: () -> Void

    var body: some View {
        Panel {
            FittingStack(spacing: 12) {
                Label(
                    count == 1
                        ? "1 suggested card is waiting for review" : "\(count) suggested cards are waiting for review",
                    systemImage: "sparkles")
                Spacer(minLength: 0)
                Button("Review", action: onReview)
                    .buttonStyle(.prominent)
                    .accessibilityIdentifier("reviewWaitingSuggestionsButton")
            }
        }
    }
}

/// The deck's problem cards, each opening its evidence.
struct NeedsAttentionPanel: View {
    let items: [CardHealth]
    let onSelect: (CardHealth) -> Void

    var body: some View {
        Panel("Needs attention", note: "Cards that keep being answered badly. Open one to see why and what to do.") {
            PanelRows(items: items) { health in
                Button {
                    onSelect(health)
                } label: {
                    HStack {
                        NeedsAttentionRow(health: health)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").foregroundStyle(.secondaryText).accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Shown once the exam date has passed and the deck is still active.
struct ExamPassedPanel: View {
    let onComplete: () -> Void
    let onSetDate: () -> Void

    var body: some View {
        Panel("Exam") {
            Label("The exam date has passed", systemImage: "calendar.badge.exclamationmark").foregroundStyle(.warning)
            Text("Cards are scheduled normally again. Mark the deck completed, or set a new exam date.")
                .foregroundStyle(.secondaryText)
            FittingStack {
                Button("Mark Completed", action: onComplete)
                Button("Set a New Date", action: onSetDate)
            }
        }
    }
}

/// Whether the deck is on course for its exam.
struct ExamPanel: View {
    let outlook: ExamOutlook

    var body: some View {
        Panel("Exam") {
            FittingStack(spacing: 12) {
                if outlook.isOnTrack {
                    Label("On track", systemImage: "checkmark.circle.fill").foregroundStyle(.success)
                } else {
                    Label("Behind", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.warning)
                }
                // A forecast that assumes every review is done on time and answered well, so it says so.
                if let recall = outlook.predictedRecall {
                    Text(
                        """
                        Recall on the day if you keep up with your reviews: \
                        \(recall.formatted(.percent.precision(.fractionLength(0))))
                        """
                    )
                    .foregroundStyle(.secondaryText)
                }
            }
            .scaledFont(.title3)
            if outlook.notStarted > 0 {
                Text(
                    """
                    \(outlook.notStarted) cards not started yet. Starting about \(outlook.newCardsPerDay) a day \
                    keeps them on pace.
                    """
                ).foregroundStyle(.secondaryText)
            }
        }
    }
}

/// Offered when every sign says the deck is learnt.
struct LearntPanel: View {
    let onComplete: () -> Void
    let onNotYet: () -> Void

    var body: some View {
        Panel {
            Label("This deck looks learnt", systemImage: "checkmark.seal.fill").scaledFont(.title3)
                .foregroundStyle(.success)
            Text(
                """
                Every outcome has enough cards and is still remembered, most cards have lasted long gaps, and each \
                card has been answered correctly in recent sessions.
                """
            ).foregroundStyle(.secondaryText)
            FittingStack {
                Button("Mark Completed", action: onComplete)
                Button("Not Yet", action: onNotYet)
            }
        }
    }
}
