import Testing

@testable import Features

@Suite("Privacy disclosure")
struct PrivacyDisclosureTests {
    private let text = PrivacyDisclosure.points.joined(separator: " ")

    @Test("it names everything the four AI requests send")
    func namesWhatIsSent() {
        for field in [
            "question", "reference answer", "grading notes", "learning outcomes", "your answer", "options",
            "explanation", "how it has gone", "pages you choose", "file's name", "revision guide",
            "decks' titles",
        ] {
            #expect(text.contains(field), "missing: \(field)")
        }
    }

    @Test("it says what is not sent, and where the key is kept")
    func saysWhatIsNot() {
        for phrase in ["other cards", "study history", "tags", "exam dates", "analytics", "Keychain"] {
            #expect(text.contains(phrase), "missing: \(phrase)")
        }
    }
}
