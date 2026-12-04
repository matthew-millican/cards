import Domain
import Foundation
import Testing

@testable import Grading

@Suite("AnthropicCardGenerator")
struct AnthropicCardGeneratorTests {
    private struct FixedClock: AppClock {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
    }

    private func generator(_ http: ScriptedHTTPClient, settings: GradingSettings = Fixtures.settings())
        -> AnthropicCardGenerator
    {
        AnthropicCardGenerator(
            keys: InMemoryKeyStore(key: "test-key"), settings: settings, http: http, clock: FixedClock(),
            retryDelays: [.zero])
    }

    /// Pages 21 to 40 of a lecture, as one chunk.
    private func request(kinds: GenerationKinds = .both, outcomes: [String] = ["Find a mean"]) -> GenerationRequest {
        GenerationRequest(
            document: Data("%PDF-1.7 pages".utf8), documentTitle: "Lecture 3", pages: 21...40, kinds: kinds,
            cardsWanted: 20, learningOutcomes: outcomes, guidance: "Focus on definitions")
    }

    private let reply = """
        {"cards": [
        {"card_type": "multiple_choice", "question": " What is the mean of 2 and 4? ", "options": ["2", "3", "4"], \
        "correct_index": 1, "reference_answer": "", "grading_notes": "", "explanation": "Add, then halve.", \
        "first_page": 2, "last_page": 3, "outcome_indices": [0, 5]},
        {"card_type": "written", "question": "Define the mean.", "options": [], "correct_index": 0, \
        "reference_answer": "The sum divided by the count.", "grading_notes": "", "explanation": "", \
        "first_page": 30, "last_page": 1, "outcome_indices": []},
        {"card_type": "multiple_choice", "question": "Broken?", "options": ["Only one"], "correct_index": 3, \
        "reference_answer": "", "grading_notes": "", "explanation": "", "first_page": 1, "last_page": 1, \
        "outcome_indices": []}
        ]}
        """

    @Test("the request sends the pages first, then the choices as JSON, streamed, to the generation model")
    func requestBody() async throws {
        let http = ScriptedHTTPClient([Fixtures.streamedReply(reply)])
        _ = try await generator(http).generate(request())

        let sent = try #require(await http.requests.first)
        #expect(sent.url?.path == "/v1/messages")
        let body = try jsonObject(sent.httpBody)
        #expect(body["model"] as? String == GradingModel.sonnet.rawValue)
        #expect(body["stream"] as? Bool == true)
        let message = try #require((body["messages"] as? [[String: Any]])?.first)
        let content = try #require(message["content"] as? [[String: Any]])
        #expect(content.map { $0["type"] as? String } == ["document", "text"])
        let source = try #require(content[0]["source"] as? [String: Any])
        #expect(source["data"] as? String == Data("%PDF-1.7 pages".utf8).base64EncodedString())
        let choices = try jsonObject(Data((content[1]["text"] as? String ?? "").utf8))
        #expect(choices["page_count"] as? Int == 20)
        #expect(choices["cards_wanted"] as? Int == 20)
        #expect(choices["exact"] as? Bool == false)
        #expect(choices["guidance"] as? String == "Focus on definitions")
    }

    @Test(
        "a number the user chose is sent as exact, the instructions ask for exactly that many, and the cost follows it")
    func exactNumber() async throws {
        var exact = request()
        exact.cardsWanted = 6
        exact.isExact = true
        let http = ScriptedHTTPClient([Fixtures.streamedReply(reply)])
        _ = try await generator(http).generate(exact)
        let sent = try #require(await http.requests.first)
        let message = try #require((try jsonObject(sent.httpBody)["messages"] as? [[String: Any]])?.first)
        let content = try #require(message["content"] as? [[String: Any]])
        let choices = try jsonObject(Data((content[1]["text"] as? String ?? "").utf8))
        #expect(choices["cards_wanted"] as? Int == 6)
        #expect(choices["exact"] as? Bool == true)
        #expect(GenerationPrompt.system.contains("write exactly cards_wanted cards"))
    }

    @Test("the instructions ask for cards that stand alone, with every piece of notation in LaTeX")
    func instructions() {
        let system = GenerationPrompt.system
        #expect(system.contains("has never seen this document"))
        #expect(system.contains("\"model B\""))
        #expect(system.contains("A language model over three"))
        #expect(system.contains("never P(w_k|w_{k-1})"))
        #expect(!system.contains("rather than \\dots"), "the list of commands to avoid has gone")
        #expect(GenerationPrompt.version >= 3)
    }

    @Test("a chart in the reply goes beneath the question as a chart block; one over the limits is dropped")
    func charts() async throws {
        let points = (1...101).map { "{\"x\": \($0), \"y\": 1}" }.joined(separator: ", ")
        let reply = """
            {"cards": [{"card_type": "written", "question": "Why does validation loss rise?", "options": [], \
            "correct_index": 0, "reference_answer": "Overfitting.", "grading_notes": "", "explanation": "Too many.", \
            "first_page": 1, "last_page": 1, "outcome_indices": [], \
            "question_chart": {"type": "line", "title": "Loss", "illustrative": true, "x": {"label": "Epoch"}, \
            "y": {"label": "Loss"}, \
            "series": [{"name": "Validation", "points": [{"x": 1, "y": 2}, {"x": 9, "y": 3}]}], \
            "marks": []}, \
            "explanation_chart": {"type": "line", "title": "", "illustrative": true, "x": {"label": "x"}, \
            "y": {"label": "y"}, "series": [{"name": "A", "points": [\(points)]}], "marks": []}}]}
            """
        let result = try await generator(ScriptedHTTPClient([Fixtures.streamedReply(reply)])).generate(request())

        let card = try #require(result.cards.first)
        let prompt = card.content.prompt
        #expect(prompt.hasPrefix("Why does validation loss rise?\n\n```chart\n"))
        #expect(prompt.hasSuffix("\n```"))
        #expect(card.explanation == "Too many.", "the chart over the limits is left out, the card kept")

        let schema = GenerationPrompt.replySchema(for: .both)
        let cards = (schema["properties"] as? [String: Any])?["cards"] as? [String: Any]
        let required = (cards?["items"] as? [String: Any])?["required"] as? [String]
        #expect(required?.contains("question_chart") == true && required?.contains("explanation_chart") == true)
        #expect((schema["$defs"] as? [String: Any])?["chart"] != nil)
        #expect(GenerationPrompt.system.contains("question_chart and explanation_chart"))
    }

    @Test("the reply format offers only the kinds of card asked for")
    func schemaKinds() {
        func kinds(_ choice: GenerationKinds) -> [String]? {
            let cards = (GenerationPrompt.replySchema(for: choice)["properties"] as? [String: Any])?["cards"]
            let item = (cards as? [String: Any])?["items"] as? [String: Any]
            let cardType = (item?["properties"] as? [String: Any])?["card_type"] as? [String: Any]
            return cardType?["enum"] as? [String]
        }
        #expect(kinds(.multipleChoice) == ["multiple_choice"])
        #expect(kinds(.written) == ["written"])
        #expect(kinds(.both) == ["multiple_choice", "written"])
    }

    @Test(
        "valid cards come back with the whole document's pages and real outcomes; invalid ones are left out, saying why"
    )
    func parsesCards() async throws {
        let result = try await generator(ScriptedHTTPClient([Fixtures.streamedReply(reply)])).generate(request())

        #expect(result.cards.count == 2)
        #expect(result.leftOut == ["it had no correct option"])
        let choice = result.cards[0]
        guard case .multipleChoice(let prompt, let options, let correctID) = choice.content else {
            Issue.record("not multiple choice")
            return
        }
        #expect(prompt == "What is the mean of 2 and 4?")
        #expect(options.first { $0.id == correctID }?.text == "3")
        #expect(choice.pages == 22...23)
        #expect(choice.outcomeIndices == [0])
        #expect(choice.explanation == "Add, then halve.")

        let written = result.cards[1]
        #expect(written.pages == 40...40, "pages past the chunk are held to it, and the last is never before the first")
        #expect(written.explanation == nil)
    }

    @Test("a reply cut off at its length limit is unusable, and still counted towards the spend")
    func cutOff() async throws {
        let settings = Fixtures.settings()
        let http = ScriptedHTTPClient([Fixtures.streamedReply(reply, stopReason: "max_tokens")])
        await #expect(throws: AppError.grading(.unusableResponse)) {
            try await generator(http, settings: settings).generate(request())
        }
        #expect(settings.spent(inMonthOf: FixedClock().now) > 0)
    }

    @Test("a stream that reports an error part way is unusable, and the pages it read still count towards the spend")
    func streamError() async throws {
        let body = Data(
            """
            data: {"type": "message_start", "message": {"usage": {"input_tokens": 50000, "output_tokens": 1}}}
            data: {"type": "error", "error": {"type": "overloaded_error"}}
            """.utf8)
        let settings = Fixtures.settings()
        let http = ScriptedHTTPClient([.reply(status: 200, body: body)])
        await #expect(throws: AppError.grading(.unusableResponse)) {
            try await generator(http, settings: settings).generate(request())
        }
        #expect(settings.spent(inMonthOf: FixedClock().now) > 0)
    }

    @Test("the estimate counts the pages with the free counting endpoint and prices the expected cards")
    func estimate() async throws {
        let count = Data("{\"input_tokens\": 40000}".utf8)
        let http = ScriptedHTTPClient([.reply(status: 200, body: count)])
        let settings = Fixtures.settings()
        let estimate = try await generator(http, settings: settings).estimate(request())

        #expect(estimate.inputTokens == 40_000)
        #expect(estimate.outputTokens == 20 * 300)
        #expect(estimate.cost == GradingModel.sonnet.cost(inputTokens: 40_000, outputTokens: 6_000))
        #expect(settings.spent(inMonthOf: FixedClock().now) == 0, "counting is free")
        let sent = try #require(await http.requests.first)
        #expect(sent.url?.path == "/v1/messages/count_tokens")
        let body = try jsonObject(sent.httpBody)
        #expect(body["stream"] == nil && body["max_tokens"] == nil && body["output_config"] == nil)
    }

    @Test("nothing is generated past the monthly limit")
    func spendLimit() async throws {
        let settings = Fixtures.settings()
        settings.addSpend(settings.monthlyCap, at: FixedClock().now)
        await #expect(throws: AppError.grading(.spendLimitReached)) {
            try await generator(ScriptedHTTPClient([]), settings: settings).generate(request())
        }
    }
}
