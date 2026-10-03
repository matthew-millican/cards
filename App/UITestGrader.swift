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
