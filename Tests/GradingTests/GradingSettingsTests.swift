import Foundation
import Testing

@testable import Grading

@Suite("GradingSettings")
struct GradingSettingsTests {
    private let october = Date(timeIntervalSince1970: 1_800_000_000)
    private let november = Date(timeIntervalSince1970: 1_800_000_000 + 40 * 86_400)

    @Test("defaults to the cheapest model and a five dollar monthly cap")
    func defaults() {
        let settings = Fixtures.settings()
        #expect(settings.model == .haiku)
        #expect(settings.monthlyCap == 5)
        #expect(settings.spent(inMonthOf: october) == 0)
    }

    @Test("the model and cap are remembered")
    func remembered() {
        let name = "cards-grading-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name) ?? .standard
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = GradingSettings(defaults: defaults)
        settings.model = .sonnet
        settings.monthlyCap = 12.5
        let reopened = GradingSettings(defaults: defaults)
        #expect(reopened.model == .sonnet)
        #expect(reopened.monthlyCap == 12.5)
    }

    @Test("spend adds up within a month and starts again in the next")
    func spendPerMonth() {
        let settings = Fixtures.settings()
        settings.addSpend(0.25, at: october)
        settings.addSpend(0.5, at: october)
        #expect(settings.spent(inMonthOf: october) == 0.75)
        #expect(settings.spent(inMonthOf: november) == 0)
    }

    @Test("each model describes its price in plain words")
    func priceDescription() {
        #expect(GradingModel.haiku.priceDescription == "$1 in, $5 out per million tokens")
        #expect(GradingModel.sonnet.priceDescription == "$2 in, $10 out per million tokens")
    }

    @Test("cost follows each model's price per million tokens")
    func cost() {
        #expect(GradingModel.haiku.cost(inputTokens: 1_000_000, outputTokens: 1_000_000) == 6)
        #expect(GradingModel.sonnet.cost(inputTokens: 1_000_000, outputTokens: 1_000_000) == 12)
        #expect(abs(GradingModel.haiku.cost(inputTokens: 1000, outputTokens: 200) - 0.002) < 1e-12)
    }
}
