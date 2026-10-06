import Scheduling
import SwiftUI

extension StudyQueue.Ready {
    /// For example "8 due · 3 new".
    var summary: String {
        let parts = [due > 0 ? "\(due) due" : nil, new > 0 ? "\(new) new" : nil].compactMap { $0 }
        return parts.isEmpty ? "Nothing due right now" : parts.joined(separator: " · ")
    }
}

/// What is ready to study, large, with the ways to start. The buttons sit to the right when they fit, and below
/// otherwise.
struct ReadyPanel<Actions: View>: View {
    let ready: StudyQueue.Ready
    @ViewBuilder let actions: Actions

    var body: some View {
        Panel {
            ViewThatFits(in: .horizontal) {
                ScaledHStack(spacing: 12) {
                    summary
                    Spacer(minLength: 0)
                    actions
                }
                ScaledVStack(alignment: .leading, spacing: 12) {
                    summary
                    FittingStack(spacing: 12) { actions }
                }
            }
        }
    }

    private var summary: some View {
        ScaledVStack(alignment: .leading, spacing: 2) {
            Text(title).scaledFont(.title2, weight: .bold)
            Text(ready.summary).foregroundStyle(.secondaryText)
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        switch ready.total {
        case 0: "All caught up"
        case 1: "1 card ready"
        default: "\(ready.total) cards ready"
        }
    }
}
