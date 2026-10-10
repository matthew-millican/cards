public import Domain
public import Foundation
public import Grading
public import Observation
public import Scheduling

/// What is known about the saved API key.
public enum KeyStatus: Equatable, Sendable {
    case noKey
    case checking
    case works
    /// Anthropic no longer accepts it.
    case rejected
    /// The check did not get an answer, so the key may well be fine.
    case couldNotCheck
}

@MainActor
@Observable
public final class SettingsViewModel: ErrorReporting {
    /// The key being typed or pasted. It is never shown again once saved.
    public var keyDraft = ""
    public private(set) var hasKey = false
    public private(set) var keyStatus = KeyStatus.noKey
    /// Confirmation of the last thing that worked, such as "Key saved".
    public private(set) var notice: String?
    public var errorMessage: String?
    /// The automatic backups on this device, newest first. Nil where none are kept.
    public private(set) var snapshots: [BackupSnapshots.Snapshot]?
    public var snapshotFolder: URL? { backups?.directory }

    public var model: GradingModel {
        didSet { settings.model = model }
    }

    /// The model that makes cards from PDFs.
    public var generationModel: GradingModel {
        didSet { settings.generationModel = generationModel }
    }

    /// The most to spend on the AI features in a calendar month, in US dollars.
    public var monthlyCap: Double {
        didSet { settings.monthlyCap = monthlyCap }
    }

    /// How many cards a session holds, and how many of them may be new.
    public var sessionSize: Int {
        didSet { study.sessionSize = sessionSize }
    }

    public var newCardLimit: Int {
        didSet { study.newCardLimit = newCardLimit }
    }

    /// The rules for when a deck looks learnt, and for when a card is a problem.
    public var learnt: LearntThresholds {
        didSet { study.learnt = learnt }
    }

    public var cardHealth: CardHealthThresholds {
        didSet { study.cardHealth = cardHealth }
    }

    private var hasCheckedKey = false
    private let study: StudySettings
    private let backups: BackupSnapshots?
    private let keys: any APIKeyStore
    private let settings: GradingSettings
    private let grader: any AnswerGrader
    private let clock: any AppClock

    public init(environment: AppEnvironment) {
        study = environment.studySettings
        sessionSize = environment.studySettings.sessionSize
        newCardLimit = environment.studySettings.newCardLimit
        learnt = environment.studySettings.learnt
        cardHealth = environment.studySettings.cardHealth
        backups = environment.snapshots
        keys = environment.apiKeys
        settings = environment.gradingSettings
        grader = environment.grader
        clock = environment.clock
        model = environment.gradingSettings.model
        generationModel = environment.gradingSettings.generationModel
        monthlyCap = environment.gradingSettings.monthlyCap
    }

    public var spentThisMonth: Double { settings.spent(inMonthOf: clock.now) }

    public func load() async {
        await attempt {
            hasKey = try keys.load()?.isEmpty == false
            // A key not known to be refused is shown as being checked: the AI settings check it when they open.
            keyStatus = !hasKey ? .noKey : settings.keyRejectedAt == nil ? .checking : .rejected
            snapshots = try backups?.snapshots()
        }
    }

    /// Asks Anthropic whether the saved key is still accepted, which costs nothing. Done once each time Settings is
    /// opened, and not while a new key is being typed. A key that cannot be checked is not called bad.
    public func checkSavedKey() async {
        guard !hasCheckedKey, keyDraft.isBlank, let key = try? keys.load(), !key.isEmpty else { return }
        hasCheckedKey = true
        keyStatus = .checking
        do {
            try await grader.verifyKey(key)
            settings.keyRejectedAt = nil
            keyStatus = .works
        } catch AppError.grading(.invalidAPIKey) {
            settings.keyRejectedAt = clock.now
            keyStatus = .rejected
        } catch {
            keyStatus = .couldNotCheck
        }
    }

    /// Settings has been closed, so the key is checked again when it next opens.
    public func settingsClosed() {
        hasCheckedKey = false
    }

    public func resetRules() {
        learnt = LearntThresholds()
        cardHealth = CardHealthThresholds()
    }

    /// Takes a backup now, in addition to the daily one.
    public func backUpNow() async {
        guard let backups else { return }
        await attempt {
            try await backups.takeSnapshot()
            snapshots = try backups.snapshots()
        }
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
        keyStatus = .works
        settings.keyRejectedAt = nil
        notice = "Key checked and saved."
    }

    public func removeKey() async {
        notice = nil
        if await attempt({ try keys.delete() }) {
            hasKey = false
            keyStatus = .noKey
            settings.keyRejectedAt = nil
            notice = "Key removed."
        }
    }
}
