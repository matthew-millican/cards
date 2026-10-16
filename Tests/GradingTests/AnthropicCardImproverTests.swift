import Domain
import Foundation
import Testing

@testable import Grading

@Suite("AnthropicCardImprover")
struct AnthropicCardImproverTests {
    private struct FixedClock: AppClock {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
    }

    private let options = [ChoiceOption(text: "Two"), ChoiceOption(text: "Four"), ChoiceOption(text: "Five")]

    private func improver(_ http: ScriptedHTTPClient, settings: GradingSettings = Fixtures.settings())
        -> AnthropicCardImprover
    {
        AnthropicCardImprover(
            keys: InMemoryKeyStore(key: "test-key"), settings: settings, http: http, clock: FixedClock(),
            retryDelays: [.zero])
    }

    private func choiceRequest() -> RewriteRequest {
        let card = Card(
            deckID: UUID(),
            content: .multipleChoice(prompt: "2 + 2?", options: options, correctOptionID: options[1].id),
            explanation: nil, createdAt: .now)
        return RewriteRequest(card: card, learningOutcomes: ["Add"], evidence: ["Answered wrongly in 5 of 6 reviews"])
    }

    private func writtenRequest() -> RewriteRequest {
        let card = Card(
            deckID: UUID(), content: .freeText(prompt: "Define it.", referenceAnswer: "Old.", gradingNotes: nil),
            createdAt: .now)
        return RewriteRequest(card: card, learningOutcomes: [], evidence: [])
    }

    private let choiceReply = """
        {"prompt": "What is 2 + 2?", "options": ["2", "4", "5", "22"], "correct_index": 1, \
        "explanation": "Two and two make four.", "rationale": "Clearer wording and a fourth option.", \
        "changes_meaning": false}
        """

    @Test("a multiple-choice suggestion becomes the same card with new wording, keeping option identities by position")
    func choiceRewrite() async throws {
        let request = choiceRequest()
        let rewrite = try await improver(ScriptedHTTPClient([Fixtures.reply(choiceReply)])).suggestRewrite(for: request)

        guard case .multipleChoice(let prompt, let newOptions, let correctID) = rewrite.card.content else {
            Issue.record("not multiple choice")
            return
        }
        #expect(prompt == "What is 2 + 2?")
        #expect(newOptions.map(\.text) == ["2", "4", "5", "22"])
        #expect(Array(newOptions.map(\.id).prefix(3)) == options.map(\.id))
        #expect(correctID == options[1].id)
        #expect(rewrite.card.id == request.card.id)
        #expect(rewrite.card.explanation == "Two and two make four.")
        #expect(rewrite.rationale == "Clearer wording and a fourth option.")
        #expect(!rewrite.changesMeaning)
        #expect(rewrite.model == "claude-haiku-4-5")
        #expect(rewrite.promptVersion == RewritePrompt.version)
    }

    @Test("a written suggestion keeps the card's kind, and empty notes mean none")
    func writtenRewrite() async throws {
        let reply = """
            {"prompt": "Define a group.", "reference_answer": "A set with an operation.", "grading_notes": "", \
            "explanation": "", "rationale": "Names the topic.", "changes_meaning": true}
            """
        let rewrite = try await improver(ScriptedHTTPClient([Fixtures.reply(reply)])).suggestRewrite(
            for: writtenRequest())
        #expect(
            rewrite.card.content
                == .freeText(prompt: "Define a group.", referenceAnswer: "A set with an operation.", gradingNotes: nil))
        #expect(rewrite.card.explanation == nil)
        #expect(rewrite.changesMeaning)
    }

    @Test("the request sends the card as JSON, with a schema for its kind")
    func requestShape() async throws {
        let http = ScriptedHTTPClient([Fixtures.reply(choiceReply)])
        _ = try await improver(http).suggestRewrite(for: choiceRequest())

        let body = try jsonObject(await http.requests.first?.httpBody)
        let card = try jsonObject(Data(try messageText(body).utf8))
        #expect(card["card_type"] as? String == "multiple_choice")
        #expect(card["options"] as? [String] == ["Two", "Four", "Five"])
        #expect(card["correct_option_index"] as? Int == 1)
        #expect(card["evidence"] as? [String] == ["Answered wrongly in 5 of 6 reviews"])
        #expect(card["source"] is NSNull, "a card typed in has no source")

        let format = try #require((body["output_config"] as? [String: Any])?["format"] as? [String: Any])
        let schema = try #require(format["schema"] as? [String: Any])
        let required = try #require(schema["required"] as? [String])
        #expect(
            required.contains("options") && required.contains("correct_index") && !required.contains("reference_answer")
        )
    }

    @Test("a card made from a document is sent with its source, and the instructions ask for a card that stands alone")
    func sourceAndStandingAlone() async throws {
        var request = choiceRequest()
        request.card.source = CardSource(document: "Speech and Language Processing", pages: 86...87)
        let http = ScriptedHTTPClient([Fixtures.reply(choiceReply)])
        _ = try await improver(http).suggestRewrite(for: request)

        let card = try jsonObject(Data(try messageText(try jsonObject(await http.requests.first?.httpBody)).utf8))
        #expect(card["source"] as? String == "Speech and Language Processing, pages 86 to 87")
        #expect(RewritePrompt.system.contains("has never seen the source document"))
        #expect(RewritePrompt.system.contains("P(w_k|w_{k-1})"))
        #expect(RewritePrompt.version == 2)
    }

    @Test("a suggestion that is not a valid card is unusable")
    func invalidSuggestions() async {
        func reply(prompt: String = "Q", options: [String], correct: Int) -> String {
            let list = options.map { "\"\($0)\"" }.joined(separator: ", ")
            return """
                {"prompt": "\(prompt)", "options": [\(list)], "correct_index": \(correct), "explanation": "", \
                "rationale": "r", "changes_meaning": false}
                """
        }
        let replies = [
            reply(options: ["A", "A"], correct: 0),
            reply(options: ["A", "B"], correct: 5),
            reply(prompt: "", options: ["A", "B"], correct: 0),
            "not json",
        ]
        for reply in replies {
            await #expect(throws: AppError.grading(.unusableResponse)) {
                try await improver(ScriptedHTTPClient([Fixtures.reply(reply)])).suggestRewrite(for: choiceRequest())
            }
        }
    }

    @Test("the cost is counted towards the monthly spend, and a reached limit stops the request")
    func spend() async throws {
        let settings = Fixtures.settings()
        _ = try await improver(ScriptedHTTPClient([Fixtures.reply(choiceReply)]), settings: settings)
            .suggestRewrite(for: choiceRequest())
        #expect(settings.spent(inMonthOf: FixedClock().now) > 0)

        settings.monthlyCap = 0.0001
        let http = ScriptedHTTPClient([Fixtures.reply(choiceReply)])
        await #expect(throws: AppError.grading(.spendLimitReached)) {
            try await improver(http, settings: settings).suggestRewrite(for: choiceRequest())
        }
        #expect(await http.requests.isEmpty)
    }

    private func jsonObject(_ data: Data?) throws -> [String: Any] {
        let data = try #require(data)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }
}
