import Domain
import Foundation
import Grading
import Testing

@testable import Features

@MainActor
@Suite("SettingsViewModel")
struct SettingsViewModelTests {
    private func model(_ harness: Harness) -> SettingsViewModel {
        SettingsViewModel(environment: harness.environment())
    }

    @Test("starts with the saved choices and no key")
    func initialState() async {
        let harness = Harness()
        let settings = model(harness)
        await settings.load()
        #expect(!settings.hasKey)
        #expect(settings.model == .haiku)
        #expect(settings.monthlyCap == 10)
        #expect(settings.spentThisMonth == 0)
    }

    @Test("it notices a key that is already saved")
    func existingKey() async throws {
        let harness = Harness()
        try harness.keys.save("sk-saved")
        let settings = model(harness)
        await settings.load()
        #expect(settings.hasKey)
    }

    @Test("a key is checked with Anthropic first and saved only if accepted")
    func saveKey() async throws {
        let harness = Harness()
        let settings = model(harness)
        settings.keyDraft = "  sk-new  "
        await settings.saveKey()

        #expect(await harness.grader.verifiedKeys == ["sk-new"])
        #expect(try harness.keys.load() == "sk-new")
        #expect(settings.hasKey)
        #expect(settings.keyDraft.isEmpty)
        #expect(settings.notice == "Key checked and saved.")
    }

    @Test("a rejected key is not saved and the reason is shown")
    func rejectedKey() async throws {
        let harness = Harness()
        await harness.grader.rejectKeys(because: .invalidAPIKey)
        let settings = model(harness)
        settings.keyDraft = "sk-bad"
        await settings.saveKey()

        #expect(try harness.keys.load() == nil)
        #expect(!settings.hasKey)
        #expect(settings.errorMessage == GradingProblem.invalidAPIKey.message)
        #expect(settings.keyDraft == "sk-bad")
    }

    @Test("an empty key is ignored")
    func emptyKey() async {
        let harness = Harness()
        let settings = model(harness)
        settings.keyDraft = "   "
        await settings.saveKey()
        #expect(await harness.grader.verifiedKeys.isEmpty)
    }

    @Test("removing the key deletes it")
    func removeKey() async throws {
        let harness = Harness()
        try harness.keys.save("sk-saved")
        let settings = model(harness)
        await settings.load()
        await settings.removeKey()
        #expect(try harness.keys.load() == nil)
        #expect(!settings.hasKey)
    }

    @Test("changing the model or the monthly limit is remembered in the settings")
    func changesPersist() {
        let harness = Harness()
        let settings = model(harness)
        settings.model = .sonnet
        settings.monthlyCap = 20
        #expect(harness.gradingSettings.model == .sonnet)
        #expect(harness.gradingSettings.monthlyCap == 20)
    }

    @Test("it shows what has been spent this month")
    func spent() {
        let harness = Harness()
        harness.gradingSettings.addSpend(1.25, at: harness.clock.now)
        #expect(model(harness).spentThisMonth == 1.25)
    }

    private func snapshots(_ harness: Harness) -> BackupSnapshots {
        BackupSnapshots(
            service: BackupService(
                decks: harness.store, cards: harness.store, reviews: harness.store, clock: harness.clock),
            decks: harness.store,
            directory: FileManager.default.temporaryDirectory.appending(path: "cards-settings-\(UUID().uuidString)"),
            clock: harness.clock)
    }

    @Test("automatic backups are not offered where none are kept")
    func noSnapshots() async {
        let settings = model(Harness())
        await settings.load()
        #expect(settings.snapshots == nil)
        #expect(settings.snapshotFolder == nil)
    }

    @Test("the backups on this device are listed, and Back Up Now adds one")
    func backUpNow() async throws {
        let harness = Harness()
        try await harness.store.save(harness.deck("Maths"))
        let settings = SettingsViewModel(environment: harness.environment(snapshots: snapshots(harness)))
        await settings.load()
        #expect(settings.snapshots?.isEmpty == true)

        await settings.backUpNow()
        #expect(settings.snapshots?.count == 1)
        #expect(settings.snapshots?.first?.takenAt == harness.clock.now)
        #expect(settings.errorMessage == nil)
    }

    // MARK: Whether the saved key still works

    @Test("with no key, the status says so and nothing is sent to Anthropic")
    func noKeyNoCheck() async {
        let harness = Harness()
        let settings = model(harness)
        await settings.load()
        await settings.checkSavedKey()
        #expect(settings.keyStatus == .noKey)
        #expect(await harness.grader.verifiedKeys.isEmpty)
    }

    @Test("a saved key is checked, and shown to work, or as no longer accepted, or as unchecked")
    func checksSavedKey() async throws {
        let harness = Harness()
        try harness.keys.save("sk-saved")
        let settings = model(harness)
        await settings.load()

        await settings.checkSavedKey()
        #expect(settings.keyStatus == .works)
        #expect(await harness.grader.verifiedKeys == ["sk-saved"])

        await harness.grader.rejectKeys(because: .invalidAPIKey)
        settings.settingsClosed()
        await settings.checkSavedKey()
        #expect(settings.keyStatus == .rejected)
        #expect(harness.gradingSettings.keyRejectedAt != nil)

        await harness.grader.rejectKeys(because: .offline)
        settings.settingsClosed()
        await settings.checkSavedKey()
        #expect(settings.keyStatus == .couldNotCheck, "a key that could not be checked is not called bad")
    }

    @Test("a refusal remembered from an AI request shows when Settings opens, and saving a new key clears it")
    func rememberedRefusal() async throws {
        let harness = Harness()
        try harness.keys.save("sk-saved")
        harness.gradingSettings.keyRejectedAt = harness.clock.now
        let settings = model(harness)
        await settings.load()
        #expect(settings.keyStatus == .rejected)

        settings.keyDraft = "sk-new"
        await settings.saveKey()
        #expect(settings.keyStatus == .works)
        #expect(harness.gradingSettings.keyRejectedAt == nil)
    }

    @Test("the key is not checked while a new one is being typed")
    func notWhileTyping() async throws {
        let harness = Harness()
        try harness.keys.save("sk-saved")
        let settings = model(harness)
        await settings.load()
        settings.keyDraft = "sk-ne"
        await settings.checkSavedKey()
        #expect(await harness.grader.verifiedKeys.isEmpty)
    }

    @Test("the key is checked once each time Settings opens, and shown as being checked until then")
    func checkedOncePerOpening() async throws {
        let harness = Harness()
        try harness.keys.save("sk-saved")
        let settings = model(harness)
        await settings.load()
        #expect(settings.keyStatus == .checking)

        await settings.checkSavedKey()
        await settings.checkSavedKey()
        #expect(await harness.grader.verifiedKeys.count == 1)

        settings.settingsClosed()
        await settings.checkSavedKey()
        #expect(await harness.grader.verifiedKeys.count == 2)
    }
}
