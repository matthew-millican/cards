/// What the app sends to Anthropic, in the words shown to the user. It is kept next to the code that builds the
/// requests (`GradingPrompt` and `RewritePrompt`), and must be updated with them.
public enum PrivacyDisclosure {
    public static let title = "What is sent to Anthropic"

    /// One short statement each, shown as a list.
    public static let points = [
        """
        Grading a written answer sends the question, the reference answer, your grading notes, the learning outcomes \
        linked to the card, and your answer.
        """,
        """
        Asking for a rewrite sends the card (its question, options or reference answer, notes and explanation), its \
        learning outcomes, and how it has gone, such as how often it was answered wrongly.
        """,
        """
        Nothing else is sent: not your other cards, deck titles, tags or exam dates, and nothing about your device. \
        There is no analytics or tracking. Checking a key sends only the key.
        """,
        """
        Your key stays in this device's Keychain. What Anthropic does with what it receives is described in its own \
        privacy policy.
        """,
    ]
}
