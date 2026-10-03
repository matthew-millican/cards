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
