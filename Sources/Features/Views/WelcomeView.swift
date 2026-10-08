import SwiftUI

/// Shown the first time the app opens with an empty library: what the app does, and a way to begin.
struct WelcomeView: View {
    let onCreateDeck: () -> Void
    let onSkip: () -> Void

    var body: some View {
        ScrollView {
            ScaledVStack(alignment: .leading, spacing: 24) {
                ScaledVStack(alignment: .leading, spacing: 6) {
                    Text("Welcome to Cadence").scaledFont(.largeTitle, weight: .bold).accessibilityAddTraits(.isHeader)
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
                    Your library is kept on this device and backed up daily. If you are signed in to iCloud, it syncs \
                    to your other Apple devices through your own iCloud, which only you can read. Only the AI \
                    features send anything elsewhere, and Settings lists exactly what.
                    """
                )
                actions
            }
            .scaledPadding(32)
            .scaledFrame(maxWidth: 560)
        }
        .scaledFont(.body)
        #if os(macOS)
            .sheetSized(minWidth: 520)
        #endif
    }

    /// On a phone, the buttons fill the width, below a gap, as the way on; elsewhere they sit side by side.
    @ViewBuilder
    private var actions: some View {
        #if os(iOS)
            ScaledVStack(spacing: 16) {
                createDeck.buttonStyle(.prominentFullWidth)
                skip
            }
            .scaledPadding(.top, 16)
        #else
            FittingStack(spacing: 12) {
                createDeck.buttonStyle(.prominent)
                skip
            }
        #endif
    }

    private var createDeck: some View {
        Button("Create Your First Deck", action: onCreateDeck)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("createFirstDeckButton")
    }

    private var skip: some View {
        Button("Not Now", action: onSkip).accessibilityIdentifier("skipWelcomeButton")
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
