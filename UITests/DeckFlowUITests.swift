import XCTest

/// End-to-end smoke test of the Stage 1 flow against an in-memory database.
final class DeckFlowUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testCreateDeckAddCardAndDelete() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITests"]
        app.launch()

        // Empty library
        XCTAssertTrue(app.descendants(matching: .any)["No decks yet"].firstMatch.waitForExistence(timeout: 10))

        // Create a deck
        app.buttons["newDeckButton"].firstMatch.click()
        let title = app.textFields["deckTitleField"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.click()
        title.typeText("Linear Algebra")
        app.buttons["saveButton"].click()

        // It appears in the library; select it
        let row = deckRow(app, containing: "Linear Algebra")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.click()
        let noCards = app.descendants(matching: .any)["No cards yet"].firstMatch
        if !noCards.waitForExistence(timeout: 5) { print("TREE>>>\n" + app.debugDescription + "\n<<<TREE") }
        XCTAssertTrue(noCards.exists)

        // Saving an empty card is refused with a visible reason
        app.buttons["addCardButton"].firstMatch.click()
        XCTAssertTrue(app.buttons["saveButton"].waitForExistence(timeout: 5))
        app.buttons["saveButton"].click()
        XCTAssertTrue(app.descendants(matching: .any)["issueList"].firstMatch.waitForExistence(timeout: 5))
        snap(app, "empty-card-editor")

        // Cancel out of the card editor (nothing typed, so no discard prompt)
        app.buttons["Cancel"].firstMatch.click()
        XCTAssertTrue(app.buttons["saveButton"].waitForNonExistence(timeout: 2))

        // Delete the deck from the actions menu
        app.descendants(matching: .any)["deckActionsMenu"].firstMatch.click()
        app.buttons["Delete Deck…"].firstMatch.click()
        app.sheets.firstMatch.buttons["Delete Deck"].click()

        // It leaves the library
        XCTAssertTrue(app.descendants(matching: .any)["No decks yet"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    func testBuildRealisticDeckWithMathCard() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITests"]
        app.launch()
        XCTAssertTrue(app.descendants(matching: .any)["No decks yet"].firstMatch.waitForExistence(timeout: 10))

        // Deck with tags, an outcome and an exam date
        app.buttons["newDeckButton"].firstMatch.click()
        let title = app.textFields["deckTitleField"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.click()
        title.typeText("Linear Algebra")
        let tags = app.textFields["deckTagField"]
        tags.click()
        tags.typeText("maths, year 1,")
        app.buttons["addOutcomeButton"].click()
        app.typeText("Compute eigenvalues of a 2x2 matrix")
        snap(app, "1-deck-editor")
        app.buttons["saveButton"].click()

        let row = deckRow(app, containing: "Linear Algebra")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.click()
        XCTAssertTrue(app.descendants(matching: .any)["No cards yet"].firstMatch.waitForExistence(timeout: 5))
        snap(app, "2-deck-detail-empty")

        // Multiple-choice card with LaTeX
        app.buttons["addCardButton"].firstMatch.click()
        let question = app.textViews["editor-Question"]
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        question.click()
        question.typeText(
            "What are the eigenvalues of $\\begin{pmatrix}2&0\\\\0&3\\end{pmatrix}$? Recall $\\det(A-\\lambda I)=0$.")
        for (number, text) in [(1, "$2$ and $3$"), (2, "$0$ and $5$"), (3, "$1$ and $6$"), (4, "Only $6$")] {
            type(text, intoField: "option-\(number)", in: app)
        }
        app.buttons["Mark option 1 as correct"].click()
        snap(app, "3-card-editor")
        app.buttons["saveButton"].click()
        XCTAssertTrue(app.buttons["saveButton"].waitForNonExistence(timeout: 3))
        snap(app, "4-deck-detail-with-card")
    }

    // MARK: Study session

    @MainActor
    func testStudySessionWithDontKnow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITests"]
        app.launch()
        createDeck(app, title: "Capitals")
        addMultipleChoiceCard(app, question: "Capital of France?", correct: "Paris", wrong: "Lyon")

        // Start a session from Today, choosing what to study
        app.buttons["todayRow"].click()
        app.buttons["chooseStudyButton"].click()
        app.buttons["startSessionButton"].click()
        let dontKnow = app.buttons["dontKnowButton"]
        XCTAssertTrue(dontKnow.waitForExistence(timeout: 5))
        snap(app, "study-1-question")

        // "I don't know" shows the answer, and the card comes back once
        dontKnow.click()
        XCTAssertTrue(app.buttons["continueButton"].waitForExistence(timeout: 5))
        snap(app, "study-2-revealed")
        app.buttons["continueButton"].click()
        XCTAssertTrue(dontKnow.waitForExistence(timeout: 5))

        // Skip the retry too, which ends the session
        dontKnow.click()
        app.buttons["continueButton"].click()

        // Summary, then back to browsing
        XCTAssertTrue(app.buttons["doneButton"].waitForExistence(timeout: 5))
        snap(app, "study-3-summary")
        app.buttons["doneButton"].click()
        XCTAssertTrue(app.buttons["newDeckButton"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testStudyThisDeckStartsAtOnce() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITests"]
        app.launch()
        createDeck(app, title: "Rivers")
        addMultipleChoiceCard(app, question: "Longest river in France?", correct: "Loire", wrong: "Seine")

        // The deck's own Study button skips choosing what to study
        let study = app.buttons["studyDeckButton"]
        XCTAssertTrue(study.waitForExistence(timeout: 5))
        snap(app, "study-deck-1-button")
        study.click()
        XCTAssertTrue(app.buttons["answerOption-1"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["startSessionButton"].exists)

        // Ending the session goes back to the deck, and the Today row leads to the overview
        app.buttons["End Session"].click()
        app.buttons["doneButton"].click()
        XCTAssertTrue(study.waitForExistence(timeout: 5))

        // Practice goes through the card again, though it is no longer due
        app.buttons["practiseButton"].click()
        XCTAssertTrue(app.buttons["answerOption-1"].waitForExistence(timeout: 5))
        app.buttons["answerOption-1"].click()
        app.buttons["End Session"].click()
        XCTAssertTrue(app.staticTexts["Practice complete"].waitForExistence(timeout: 5))
        app.buttons["doneButton"].click()

        app.buttons["todayRow"].click()
        XCTAssertTrue(app.buttons["studyAllButton"].waitForExistence(timeout: 5))
        snap(app, "study-deck-2-today")
    }

    @MainActor
    func testAmbientSwitchSaysWhenTheNextCardComes() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITests"]
        app.launch()
        let ambientSwitch = app.descendants(matching: .any)["ambientSwitch"].firstMatch
        XCTAssertTrue(ambientSwitch.waitForExistence(timeout: 5))
        // The status changes from describing ambient mode to saying when its next card comes, whatever the reason.
        let offStatus = app.staticTexts.containing(NSPredicate(format: "value BEGINSWITH 'A quick card'")).firstMatch
        XCTAssertTrue(offStatus.waitForExistence(timeout: 5))
        ambientSwitch.click()
        XCTAssertTrue(offStatus.waitForNonExistence(timeout: 2))
        ambientSwitch.click()
        XCTAssertTrue(offStatus.waitForExistence(timeout: 5))
    }

    @MainActor
    func testArrowKeysWorkFromLaunch() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITests", "-DemoData"]
        app.launch()
        XCTAssertTrue(app.windows["Today"].waitForExistence(timeout: 10))
        // With nothing selected, ↓ selects the first deck, without a click first.
        app.typeKey(.downArrow, modifierFlags: [])
        XCTAssertTrue(app.windows["Today"].waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testArrowKeysMoveThroughTheDecks() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITests"]
        app.launch()
        createDeck(app, title: "Alpha")
        createDeck(app, title: "Beta")
        // The newest deck is first; clicking it gives the list the keyboard.
        XCTAssertTrue(app.windows["Beta"].waitForExistence(timeout: 5))
        deckRow(app, containing: "Beta").click()
        app.typeKey(.downArrow, modifierFlags: [])
        XCTAssertTrue(app.windows["Alpha"].waitForExistence(timeout: 5))
        app.typeKey(.upArrow, modifierFlags: [])
        XCTAssertTrue(app.windows["Beta"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testMakeCardsFromAPDF() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITests", "-OpenSamplePDF"]
        app.launch()

        // Choose, then see the cost before anything is made
        let estimate = app.buttons["estimateButton"]
        XCTAssertTrue(estimate.waitForExistence(timeout: 10))
        snap(app, "pdf-1-choices")
        estimate.click()
        let generate = app.buttons["generateButton"]
        XCTAssertTrue(generate.waitForExistence(timeout: 5))
        generate.click()

        // Review the suggestions, then add them
        let review = app.buttons["reviewSuggestionsButton"]
        XCTAssertTrue(review.waitForExistence(timeout: 10))
        snap(app, "pdf-2-generated")
        review.click()
        let add = app.buttons["addSuggestionsButton"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        snap(app, "pdf-3-review")
        add.click()
        XCTAssertTrue(add.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Cards (3)"].waitForExistence(timeout: 5))
        snap(app, "pdf-4-deck")
    }

    @MainActor
    func testWrittenAnswerIsGradedAndOverridden() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITests"]
        app.launch()
        createDeck(app, title: "Algebra")

        // A free-text card
        app.buttons["addCardButton"].firstMatch.click()
        app.buttons["Free text"].click()
        let question = app.textViews["editor-Question"]
        XCTAssertTrue(question.waitForExistence(timeout: 5))
        question.click()
        question.typeText("Define a group.")
        let reference = app.textViews["editor-Reference answer"]
        reference.click()
        reference.typeText("A set with an associative operation, an identity and inverses.")
        app.buttons["saveButton"].click()
        XCTAssertTrue(app.buttons["saveButton"].waitForNonExistence(timeout: 3))

        // Study it
        app.buttons["todayRow"].click()
        app.buttons["chooseStudyButton"].click()
        app.buttons["startSessionButton"].click()
        let answer = app.textViews["editor-Your answer"]
        XCTAssertTrue(answer.waitForExistence(timeout: 5))
        answer.click()
        answer.typeText("A set with an operation and an identity.")
        snap(app, "written-1-answer")
        app.buttons["submitAnswerButton"].click()

        // The grade appears, with a way to disagree
        XCTAssertTrue(app.descendants(matching: .any)["gradeScore"].firstMatch.waitForExistence(timeout: 10))
        snap(app, "written-2-graded")
        app.buttons["overrideButton"].click()

        // Overriding a good grade with "I got this wrong" brings the card back once
        XCTAssertTrue(app.buttons["submitAnswerButton"].waitForExistence(timeout: 5))
        app.buttons["dontKnowButton"].click()
        XCTAssertTrue(app.buttons["continueButton"].waitForExistence(timeout: 5))
        snap(app, "written-3-dont-know")
        app.buttons["continueButton"].click()
        XCTAssertTrue(app.buttons["doneButton"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testSettingsShowKeyModelAndSpending() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITests"]
        app.launch()
        app.buttons["More"].firstMatch.click()
        app.buttons["Settings…"].firstMatch.click()
        app.buttons["AI"].firstMatch.click()
        XCTAssertTrue(app.secureTextFields["apiKeyField"].waitForExistence(timeout: 5))
        snap(app, "settings")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(app.secureTextFields["apiKeyField"].waitForNonExistence(timeout: 2))
    }

    @MainActor
    func testMatchThisDeviceFollowsTheMacsDarkMode() throws {
        // Only meaningful when the Mac itself is in dark mode.
        guard UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" else {
            throw XCTSkip("The Mac is not in dark mode")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-UITests", "-appearance.theme", "light"]
        app.launch()
        app.typeKey(",", modifierFlags: .command)
        app.buttons["General"].firstMatch.click()
        let settings = app.windows["General"]
        XCTAssertTrue(settings.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(brightness(of: settings), 0.6, "A picked Light theme is light")

        app.buttons["Match this device"].firstMatch.click()
        sleep(1)
        XCTAssertLessThan(brightness(of: settings), 0.4, "Match this device follows the Mac's dark mode")
    }
}
