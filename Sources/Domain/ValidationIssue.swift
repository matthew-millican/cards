/// A single reason a deck or card cannot be saved. Shown inline in editors.
public enum ValidationIssue: Sendable, Equatable {
    case deckTitleEmpty
    case deckTitleTooLong(max: Int)
    case tooManyTags(max: Int)
    case tagTooLong(max: Int)
    case tooManyOutcomes(max: Int)
    case outcomeEmpty
    case promptEmpty
    case tooFewOptions(min: Int)
    case tooManyOptions(max: Int)
    case optionEmpty
    case duplicateOptions
    case noCorrectOption
    case referenceAnswerEmpty

    public var message: String {
        switch self {
        case .deckTitleEmpty: "Give the deck a title."
        case .deckTitleTooLong(let max): "The title can be at most \(max) characters."
        case .tooManyTags(let max): "A deck can have at most \(max) tags."
        case .tagTooLong(let max): "Tags can be at most \(max) characters."
        case .tooManyOutcomes(let max): "A deck can have at most \(max) learning outcomes."
        case .outcomeEmpty: "Learning outcomes can't be blank."
        case .promptEmpty: "Write the question."
        case .tooFewOptions(let min): "Add at least \(min) answer options."
        case .tooManyOptions(let max): "Use at most \(max) answer options."
        case .optionEmpty: "Answer options can't be blank."
        case .duplicateOptions: "Answer options must all be different."
        case .noCorrectOption: "Mark one option as correct."
        case .referenceAnswerEmpty: "Write the reference answer."
        }
    }
}
