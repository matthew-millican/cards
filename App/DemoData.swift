#if DEBUG
    import Domain
    import Features
    import Foundation
    import Scheduling

    /// Sample decks with weeks of study history, for looking at the app without real data. Every sample deck has the
    /// tag `demoTag`, which is how they are found again to be removed. See `make demo`, `make seed` and `make unseed`.
    enum DemoData {
        private struct Question {
            let prompt: String
            let correct: String
            let wrong: [String]
            let explanation: String
        }

        private struct Template {
            let title: String
            let tags: [String]
            let outcomes: [String]
            let questions: [Question]
            /// Days until the exam, negative if it has passed. Nil for no exam.
            let examInDays: Int?
            /// The share of the deck studied so far, and how often an answer is right.
            let startedShare: Double
            let accuracy: Double
        }

        private static let demoTag = "demo"
        private static let historyDays = 45
        private static let newCardsPerDay = 3
        private static let skippedDayChance = 0.2
        private static let dontKnowChance = 0.3
        private static let temptingOptionChance = 0.7
        /// The most recent days are always studied, so there is a streak.
        private static let streakDays = 3

        private static let templates = [
            Template(
                title: "Tagged",
                tags: [
                    "algebra", "calculus", "statistics", "probability", "linear-algebra", "optimisation", "proofs",
                    "exam", "revision", "week-1", "week-2", "week-3", "week-4", "lecture-notes", "past-papers",
                ],
                outcomes: [], questions: [], examInDays: nil, startedShare: 0, accuracy: 0),
            Template(
                title: "Blank", tags: [], outcomes: [], questions: [], examInDays: nil, startedShare: 0,
                accuracy: 0),
            Template(
                title: "Calculus", tags: ["maths"], outcomes: ["Differentiate powers", "Spot the power rule"],
                questions: (2...13).map(derivative), examInDays: nil, startedShare: 1, accuracy: 0.97),
            Template(
                title: "Statistics", tags: ["maths", "exam"],
                outcomes: ["Find a mean", "Compare means", "Read a mean from a list"],
                questions: (0..<24).map(mean), examInDays: 21, startedShare: 0.6, accuracy: 0.8),
            Template(
                title: "Probability", tags: ["maths"], outcomes: ["Count outcomes", "Work out a probability"],
                questions: (2...12).map(diceSum), examInDays: nil, startedShare: 0.5, accuracy: 0.65),
            Template(
                title: "Hard facts", tags: ["maths"], outcomes: ["Add small numbers"],
                questions: (10...17).map(sum), examInDays: nil, startedShare: 1, accuracy: 0.3),
            Template(
                title: "Machine learning", tags: ["data-science"], outcomes: ["Read a training curve"],
                questions: [overfitting, busiestDay], examInDays: nil, startedShare: 0, accuracy: 0),
            Template(
                title: "Old module", tags: ["archive"], outcomes: ["Add small numbers"],
                questions: (1...6).map(sum), examInDays: -3, startedShare: 1, accuracy: 0.9),
        ]

        /// Charts, written as card text: a line chart with a mark, and a bar chart of categories.
        private static let overfitting = Question(
            prompt: """
                What is happening after epoch 5?
                ```chart
                {"type": "line", "title": "Training and validation loss", "illustrative": true,
                 "x": {"label": "Epoch"}, "y": {"label": "Loss"},
                 "series": [{"name": "Training", "points": [{"x": 1, "y": 2.1}, {"x": 3, "y": 1.2}, {"x": 5, "y": 0.8},
                   {"x": 7, "y": 0.5}, {"x": 10, "y": 0.3}]},
                  {"name": "Validation", "points": [{"x": 1, "y": 2.2}, {"x": 3, "y": 1.4}, {"x": 5, "y": 1.1},
                   {"x": 7, "y": 1.2}, {"x": 10, "y": 1.5}]}],
                 "marks": [{"axis": "x", "value": 5, "label": "Validation loss turns"}]}
                ```
                """,
            correct: "Overfitting", wrong: ["Underfitting", "A learning rate too low", "Data leakage"],
            explanation: "Training loss keeps falling while validation loss rises: it is learning the data's noise.")

        private static let busiestDay = Question(
            prompt: """
                Which day had the most sales?
                ```chart
                {"type": "bar", "x": {"label": "Day"}, "y": {"label": "Sales"},
                 "series": [{"name": "Sales", "points": [{"x": "Mon", "y": 12}, {"x": "Tue", "y": 18},
                   {"x": "Wed", "y": 9}, {"x": "Thu", "y": 15}]}]}
                ```
                """,
            correct: "Tuesday", wrong: ["Monday", "Wednesday", "Thursday"],
            explanation: "Tuesday's bar is the tallest, at 18.")

        private static func derivative(_ power: Int) -> Question {
            Question(
                prompt: "What is $\\frac{d}{dx}\\, x^{\(power)}$?", correct: "$\(power)x^{\(power - 1)}$",
                wrong: ["$x^{\(power - 1)}$", "$\(power)x^{\(power)}$", "$\\frac{x^{\(power + 1)}}{\(power + 1)}$"],
                explanation: "Power rule: bring the power down and reduce it by one.")
        }

        private static func mean(_ start: Int) -> Question {
            let values = [start + 2, start + 4, start + 6, start + 8].map(String.init).joined(separator: ", ")
            return Question(
                prompt: "What is the mean of \(values)?", correct: "\(start + 5)",
                wrong: ["\(start + 4)", "\(start + 6)", "\(start + 3)"],
                explanation: "Add the values and divide by how many there are.")
        }

        private static func diceSum(_ total: Int) -> Question {
            let ways = 6 - abs(total - 7)
            return Question(
                prompt: "Two fair dice are rolled. What is the probability the total is \(total)?",
                correct: "$\\frac{\(ways)}{36}$",
                wrong: ["$\\frac{\(ways + 1)}{36}$", "$\\frac{\(ways + 2)}{36}$", "$\\frac{1}{6}$"],
                explanation: "Count the pairs that make \(total) and divide by the 36 equally likely pairs.")
        }

        private static func sum(_ first: Int) -> Question {
            Question(
                prompt: "What is $\(first) + 4$?", correct: "\(first + 4)",
                wrong: ["\(first + 3)", "\(first + 5)", "\(first + 6)"],
                explanation: "Count on from \(first).")
        }

        /// Permanently deletes the sample decks, with their cards and history, and nothing else.
        static func remove(from environment: AppEnvironment) async throws {
            for deck in try await environment.decks.decks() where deck.tags.contains(demoTag) {
                try await environment.decks.purge(id: deck.id)
            }
        }

        /// Saves the sample decks and replays their study history, so progress, charts and exam dates have data.
        /// Does nothing if the sample decks are already there.
        static func seed(into environment: AppEnvironment, now: Date) async throws {
            guard try await environment.decks.decks().allSatisfy({ !$0.tags.contains(demoTag) }) else { return }
            var random = SeededGenerator(state: 2026)
            for template in templates {
                let created = now.addingTimeInterval(-Double(historyDays + 1) * 86_400)
                let outcomes = template.outcomes.map { LearningOutcome(text: $0) }
                let examDate = template.examInDays.map { now.addingTimeInterval(Double($0) * 86_400) }
                let deck = Deck(
                    title: template.title, tags: template.tags + [demoTag], outcomes: outcomes, examDate: examDate,
                    createdAt: created)
                try await environment.decks.save(deck)

                var cards: [Card] = []
                for (index, question) in template.questions.enumerated() {
                    let correct = ChoiceOption(text: question.correct)
                    let options = ([correct] + question.wrong.map { ChoiceOption(text: $0) }).shuffled(using: &random)
                    let card = Card(
                        deckID: deck.id,
                        content: .multipleChoice(
                            prompt: question.prompt, options: options, correctOptionID: correct.id),
                        explanation: question.explanation, outcomeIDs: [outcomes[index % outcomes.count].id],
                        createdAt: created)
                    try await environment.cards.save(card)
                    cards.append(card)
                }
                try await replayHistory(of: cards, in: template, environment, now: now, &random)
            }
        }

        /// Right with probability `accuracy`. A wrong answer is sometimes "I don't know", and otherwise usually the
        /// same tempting option, as with a card whose wrong option is misleading.
        private static func answer(
            to card: Card, accuracy: Double, _ random: inout SeededGenerator
        ) -> (outcome: ReviewOutcome, chosen: UUID?) {
            guard case .multipleChoice(_, let options, let correctID) = card.content else { return (.incorrect, nil) }
            if Double.random(in: 0..<1, using: &random) < accuracy { return (.correct, correctID) }
            if Double.random(in: 0..<1, using: &random) < dontKnowChance { return (.dontKnow, nil) }
            let wrong = options.filter { $0.id != correctID }
            let tempting = Double.random(in: 0..<1, using: &random) < temptingOptionChance
            return (.incorrect, (tempting ? wrong.first : wrong.randomElement(using: &random))?.id)
        }

        private static func replayHistory(
            of cards: [Card], in template: Template, _ environment: AppEnvironment, now: Date,
            _ random: inout SeededGenerator
        ) async throws {
            let examDate = template.examInDays.map { now.addingTimeInterval(Double($0) * 86_400) }
            let fsrs = FSRS()
            var states: [UUID: MemoryState] = [:]
            let cardsToStart = Int(Double(cards.count) * template.startedShare)

            for daysAgo in stride(from: historyDays, through: 1, by: -1) {
                let date = now.addingTimeInterval(-Double(daysAgo) * 86_400)
                if daysAgo > streakDays, Double.random(in: 0..<1, using: &random) < skippedDayChance { continue }
                let notStarted = cards.filter { states[$0.id] == nil }.prefix(max(0, cardsToStart - states.count))
                let due = cards.filter { states[$0.id].map { $0.dueAt <= date } ?? false }
                for card in due + notStarted.prefix(newCardsPerDay) {
                    let (outcome, chosen) = answer(to: card, accuracy: template.accuracy, &random)
                    let mode: ReviewMode = Double.random(in: 0..<1, using: &random) < 0.15 ? .ambient : .session
                    let seconds = Double.random(in: 2..<25, using: &random)
                    let rating = outcome.rating(responseTime: seconds, mode: mode)
                    let state = fsrs.review(states[card.id], rating: rating, at: date, examDate: examDate)
                    let event = ReviewEvent(
                        cardID: card.id, deckID: card.deckID, reviewedAt: date, mode: mode, outcome: outcome,
                        rating: rating, responseTime: seconds, selectedOptionID: chosen)
                    try await environment.reviews.record(event, state: state)
                    states[card.id] = state
                }
            }
        }
    }

    /// A random number generator that gives the same numbers every time, so the sample data does not change.
    private struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state
        }
    }
#endif
