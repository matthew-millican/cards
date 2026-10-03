import Domain
import Foundation
public import Grading
public import Observation

@MainActor
@Observable
public final class SettingsViewModel: ErrorReporting {
    /// The key being typed or pasted. It is never shown again once saved.
    public var keyDraft = ""
    public private(set) var hasKey = false
    /// Confirmation of the last thing that worked, such as "Key saved".
    public private(set) var notice: String?
    public var errorMessage: String?

    public var model: GradingModel {
        didSet { settings.model = model }
    }

    /// The most to spend on grading in a calendar month, in US dollars.
    public var monthlyCap: Double {
        didSet { settings.monthlyCap = monthlyCap }
    }

    private let keys: any APIKeyStore
    private let settings: GradingSettings
    private let grader: any AnswerGrader
    private let clock: any AppClock

    public init(environment: AppEnvironment) {
        keys = environment.apiKeys
        settings = environment.gradingSettings
        grader = environment.grader
        clock = environment.clock
        model = environment.gradingSettings.model
        monthlyCap = environment.gradingSettings.monthlyCap
    }

    public var spentThisMonth: Double { settings.spent(inMonthOf: clock.now) }

    public func load() async {
        await attempt { hasKey = try keys.load()?.isEmpty == false }
    }

    /// Checks the key with Anthropic and, only if it is accepted, saves it.
    public func saveKey() async {
        let key = keyDraft.trimmed
        guard !key.isEmpty else { return }
        notice = nil
        let saved = await attempt {
            try await grader.verifyKey(key)
            try keys.save(key)
        }
        guard saved else { return }
        keyDraft = ""
        hasKey = true
        notice = "Key checked and saved."
    }

    public func removeKey() async {
        notice = nil
        if await attempt({ try keys.delete() }) {
            hasKey = false
            notice = "Key removed."
        }
    }
}
