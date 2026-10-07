import Domain

/// Stands in for the real grader when the app is launched by UI tests, so they need no network or API key.
struct UITestGrader: AnswerGrader {
    func grade(_ request: GradingRequest) async throws -> Grade {
        Grade(
            score: 0.8, feedback: "Good answer.", matchedPoints: ["the core idea"], missingPoints: ["one detail"],
            model: "ui-test", promptVersion: 0)
    }

    func verifyKey(_ key: String) async throws {}
}

/// Stands in for the real card generator when the app is launched by UI tests or with demo data: one card per page,
/// after a short pause so the progress can be seen.
struct UITestGenerator: CardGenerator {
    func estimate(_ request: GenerationRequest) async throws -> GenerationEstimate {
        GenerationEstimate(
            inputTokens: request.pages.count * 3_000, outputTokens: request.pages.count * 300, cost: 0.12)
    }

    func generate(_ request: GenerationRequest) async throws -> GenerationResult {
        try await Task.sleep(for: .milliseconds(500))
        let cards = request.pages.map { page in
            let isWritten = request.kinds == .written || (request.kinds == .both && page.isMultiple(of: 2))
            let options = [ChoiceOption(text: "The sum over the count"), ChoiceOption(text: "The middle value")]
            let content: CardContent =
                isWritten
                ? .freeText(
                    prompt: "Explain the idea on page \(page).", referenceAnswer: "The idea on page \(page).",
                    gradingNotes: nil)
                : .multipleChoice(
                    prompt: "What is the mean, as page \(page) defines it?", options: options,
                    correctOptionID: options[0].id)
            return SuggestedCard(
                content: content, explanation: "From the stand-in generator.", pages: page...page,
                outcomeIndices: request.learningOutcomes.isEmpty ? [] : [0])
        }
        return GenerationResult(cards: cards, unusable: 0)
    }
}

/// Stands in for the real improver when the app is launched by UI tests or with demo data.
struct UITestImprover: CardImprover {
    func suggestRewrite(for request: RewriteRequest) async throws -> CardRewrite {
        var card = request.card
        switch card.content {
        case .multipleChoice(let prompt, let options, let correct):
            card.content = .multipleChoice(prompt: "Clearer: " + prompt, options: options, correctOptionID: correct)
        case .freeText(let prompt, let reference, let notes):
            card.content = .freeText(prompt: "Clearer: " + prompt, referenceAnswer: reference, gradingNotes: notes)
        }
        card.explanation = "Added by the stand-in improver."
        return CardRewrite(
            card: card, rationale: "A stand-in suggestion for testing.", changesMeaning: false, model: "ui-test",
            promptVersion: 0)
    }
}
