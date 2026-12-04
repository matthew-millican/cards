import Domain
import Foundation
import Testing

@testable import Grading

@Suite("AnthropicCurriculumChecker")
struct AnthropicCurriculumCheckerTests {
    private func checker(_ http: ScriptedHTTPClient) -> AnthropicCurriculumChecker {
        AnthropicCurriculumChecker(
            keys: InMemoryKeyStore(key: "test-key"), settings: Fixtures.settings(), http: http, retryDelays: [.zero])
    }

    private func request(_ guide: CurriculumGuide) -> CurriculumCheckRequest {
        CurriculumCheckRequest(
            guide: guide,
            decks: [
                .init(
                    title: "Statistics", outcomes: ["Find a mean"],
                    cards: [.init(number: 1, question: "What is the mean of 2 and 4?", answer: "3")])
            ])
    }

    /// The content blocks of the one message sent.
    private func content(_ http: ScriptedHTTPClient) async throws -> [[String: Any]] {
        let body = try jsonObject(try #require(await http.requests.first).httpBody)
        #expect(body["stream"] as? Bool == true)
        let message = try #require((body["messages"] as? [[String: Any]])?.first)
        return try #require(message["content"] as? [[String: Any]])
    }

    private let reply = """
        {"summary": " Most topics are covered. ", "topics": [
        {"title": "Means", "section": "Basics", "coverage": "covered", "card_numbers": [1], "note": "Tested."},
        {"title": "Variance", "section": "", "coverage": "missing", "card_numbers": [], "note": "Add a card."},
        {"title": "Odd", "section": "", "coverage": "mostly", "card_numbers": [], "note": ""},
        {"title": " ", "section": "", "coverage": "covered", "card_numbers": [], "note": ""}
        ]}
        """

    @Test("a PDF guide is sent first, as a document, then the decks as JSON")
    func pdfGuide() async throws {
        let http = ScriptedHTTPClient([Fixtures.streamedReply(reply)])
        _ = try await checker(http).check(request(.pdf(Data("%PDF-1.7 guide".utf8))))

        let content = try await content(http)
        #expect(content.map { $0["type"] as? String } == ["document", "text"])
        let source = try #require(content[0]["source"] as? [String: Any])
        #expect(source["data"] as? String == Data("%PDF-1.7 guide".utf8).base64EncodedString())
        let fields = try jsonObject(Data((content[1]["text"] as? String ?? "").utf8))
        #expect(fields["guide_text"] == nil)
        let deck = try #require((fields["decks"] as? [[String: Any]])?.first)
        #expect(deck["title"] as? String == "Statistics")
        #expect(deck["learning_outcomes"] as? [String] == ["Find a mean"])
        let card = try #require((deck["cards"] as? [[String: Any]])?.first)
        #expect(card["number"] as? Int == 1)
        #expect(card["answer"] as? String == "3")
    }

    @Test("a text guide is sent in the JSON, with no document")
    func textGuide() async throws {
        let http = ScriptedHTTPClient([Fixtures.streamedReply(reply)])
        _ = try await checker(http).check(request(.text("1. Means")))

        let content = try await content(http)
        #expect(content.map { $0["type"] as? String } == ["text"])
        let fields = try jsonObject(Data((content[0]["text"] as? String ?? "").utf8))
        #expect(fields["guide_text"] as? String == "1. Means")
    }

    @Test("the reply's topics are read in order; one without a title or with an unknown coverage is dropped")
    func parsesReply() async throws {
        let reply = try await checker(ScriptedHTTPClient([Fixtures.streamedReply(reply)])).check(request(.text("x")))

        #expect(reply.summary == "Most topics are covered.")
        #expect(
            reply.topics == [
                .init(title: "Means", section: "Basics", coverage: .covered, cardNumbers: [1], note: "Tested."),
                .init(title: "Variance", section: nil, coverage: .missing, cardNumbers: [], note: "Add a card."),
            ])
    }

    @Test("the reply format names every coverage, and requires every field")
    func schema() throws {
        let properties = try #require(CurriculumPrompt.replySchema["properties"] as? [String: Any])
        let topics = try #require(properties["topics"] as? [String: Any])
        let topic = try #require(topics["items"] as? [String: Any])
        let fields = try #require(topic["properties"] as? [String: Any])
        let coverage = try #require(fields["coverage"] as? [String: Any])
        #expect(coverage["enum"] as? [String] == CurriculumCoverage.allCases.map(\.rawValue))
        #expect(Set(topic["required"] as? [String] ?? []) == Set(fields.keys))
        #expect(topic["additionalProperties"] as? Bool == false)
    }
}
