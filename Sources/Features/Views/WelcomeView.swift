import SwiftUI

/// Shown the first time the app opens with an empty library: what the app does, and a way to begin.
struct WelcomeView: View {
    let onCreateDeck: () -> Void
    let onSkip: () -> Void

    var body: some View {
        ScrollView {
            ScaledVStack(alignment: .leading, spacing: 24) {
                ScaledVStack(alignment: .leading, spacing: 6) {
                    Text("Welcome to Cards").scaledFont(.largeTitle, weight: .bold).accessibilityAddTraits(.isHeader)
                    Text("Flash cards built around what you need to know.")
                        .scaledFont(.title3)
                        .foregroundStyle(.secondaryText)
                }
                point(
                    "rectangle.stack", "Start with a deck",
                    """
                    Give it a title, topic tags and the learning outcomes you need to reach. Add an exam date if you \
                    have one.
                    """
                )
                point(
                    "square.and.pencil", "Add cards",
                    "Multiple choice, or written answers that Anthropic's AI can grade once you add a key in Settings.")
                point(
                    "brain.head.profile", "Study your way",
                    """
                    Sit down for a session, or let Ambient mode show a card now and then. Cards you are about to \
                    forget come first.
                    """
                )
                point(
                    "lock.shield", "Your data stays with you",
                    """
                    Everything is kept on this device, and backed up daily. Only the AI features send anything out, \
                    and Settings lists exactly what.
                    """
                )
                FittingStack(spacing: 12) {
                    Button("Create Your First Deck", action: onCreateDeck)
                        .buttonStyle(.prominent)
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("createFirstDeckButton")
                    Button("Not Now", action: onSkip)
                        .accessibilityIdentifier("skipWelcomeButton")
                }
            }
            .scaledPadding(32)
            .scaledFrame(maxWidth: 560)
        }
        .scaledFont(.body)
        #if os(macOS)
            .sheetSized(minWidth: 520)
        #endif
    }

    private func point(_ symbol: String, _ title: String, _ detail: String) -> some View {
        ScaledHStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .scaledFont(.title2)
                .foregroundStyle(.accentText)
                .scaledFrame(minWidth: 32, maxWidth: 32)
                .accessibilityHidden(true)
            ScaledVStack(alignment: .leading, spacing: 2) {
                Text(title).scaledFont(.headline)
                Text(detail).foregroundStyle(.secondaryText)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
