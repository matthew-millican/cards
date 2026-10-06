import XCTest

/// End-to-end smoke test of the Stage 1 flow against an in-memory database.
final class DeckFlowUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// Deck rows are one combined accessibility element, identified as "deckRow".
    @MainActor
    private func deckRow(_ app: XCUIApplication, containing title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "deckRow")
            .containing(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", title, title)).firstMatch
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
        XCTAssertFalse(app.buttons["saveButton"].waitForExistence(timeout: 2))

        // Delete the deck from the actions menu
        app.descendants(matching: .any)["deckActionsMenu"].firstMatch.click()
        app.buttons["Delete Deck…"].firstMatch.click()
        app.sheets.firstMatch.buttons["Delete Deck"].click()

        // It leaves the library
        XCTAssertTrue(app.descendants(matching: .any)["No decks yet"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
    /// Types into a field of the open sheet, scrolling the sheet first if the field is hidden behind its button bar.
    private func type(_ text: String, intoField identifier: String, in app: XCUIApplication) {
        let field = app.descendants(matching: .any)[identifier].firstMatch
        scrollIntoView(field, in: app)
        field.click()
        field.typeText(text)
    }

    /// Scrolls the open sheet until `element` is clear of its button bar, so a click reaches it.
    private func scrollIntoView(_ element: XCUIElement, in app: XCUIApplication) {
        let sheet = app.sheets.firstMatch
        let buttonBarHeight = 100.0
        var delta = -150.0
        var scrolls = 0
        while element.frame.maxY > sheet.frame.maxY - buttonBarHeight && scrolls < 10 {
            let before = element.frame.minY
            sheet.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: delta)
            if element.frame.minY > before { delta = -delta }
            scrolls += 1
        }
    }

    private func snap(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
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
        XCTAssertFalse(app.buttons["saveButton"].waitForExistence(timeout: 3))
        snap(app, "4-deck-detail-with-card")
    }

    // MARK: Study session

    @MainActor
    private func createDeck(_ app: XCUIApplication, title: String) {
        app.buttons["newDeckButton"].firstMatch.click()
        let titleField = app.textFields["deckTitleField"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.click()
        titleField.typeText(title)
        app.buttons["saveButton"].click()
        let row = deckRow(app, containing: title)
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.click()
    }

    @MainActor
    private func addMultipleChoiceCard(_ app: XCUIApplication, question: String, correct: String, wrong: String) {
        app.buttons["addCardButton"].firstMatch.click()
        let questionField = app.textViews["editor-Question"]
        XCTAssertTrue(questionField.waitForExistence(timeout: 5))
        questionField.click()
        questionField.typeText(question)
        for (id, text) in [("option-1", correct), ("option-2", wrong), ("option-3", "Neither"), ("option-4", "Both")] {
            type(text, intoField: id, in: app)
        }
        app.buttons["Mark option 1 as correct"].click()
        app.buttons["saveButton"].click()
        XCTAssertFalse(app.buttons["saveButton"].waitForExistence(timeout: 3))
    }

    @MainActor
    func testStudySessionWithDontKnow() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-UITests"]
        app.launch()
        createDeck(app, title: "Capitals")
        addMultipleChoiceCard(app, question: "Capital of France?", correct: "Paris", wrong: "Lyon")

        // Start a session in Session mode
        app.buttons["Session"].click()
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

        // Ending the session goes back to the deck
        app.buttons["End Session"].click()
        app.buttons["doneButton"].click()
        XCTAssertTrue(study.waitForExistence(timeout: 5))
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
        XCTAssertFalse(app.buttons["saveButton"].waitForExistence(timeout: 3))

        // Study it
        app.buttons["Session"].click()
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
        XCTAssertTrue(app.secureTextFields["apiKeyField"].waitForExistence(timeout: 5))
        snap(app, "settings")
        app.buttons["Done"].click()
        XCTAssertFalse(app.secureTextFields["apiKeyField"].waitForExistence(timeout: 2))
    }

    /// How bright the middle of the window is, from 0 (black) to 1 (white).
    private func brightness(of window: XCUIElement) -> Double {
        let image = window.screenshot().image
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return -1 }
        let centre = CGRect(x: cgImage.width / 2 - 40, y: cgImage.height / 2 - 40, width: 80, height: 80)
        guard let crop = cgImage.cropping(to: centre), let data = crop.dataProvider?.data,
            let bytes = CFDataGetBytePtr(data)
        else { return -1 }
        let perPixel = crop.bitsPerPixel / 8
        var total = 0.0
        for index in 0..<(crop.width * crop.height) {
            let pixel = index * perPixel
            total += (Double(bytes[pixel]) + Double(bytes[pixel + 1]) + Double(bytes[pixel + 2])) / (3 * 255)
        }
        return total / Double(crop.width * crop.height)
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
        app.buttons["More"].firstMatch.click()
        app.buttons["Settings…"].firstMatch.click()
        XCTAssertTrue(app.secureTextFields["apiKeyField"].waitForExistence(timeout: 5))
        let sheet = app.sheets.firstMatch
        XCTAssertGreaterThan(brightness(of: sheet), 0.6, "A picked Light theme is light")

        let matchDevice = app.buttons["Match this device"].firstMatch
        scrollIntoView(matchDevice, in: app)
        matchDevice.click()
        sleep(1)
        XCTAssertLessThan(brightness(of: sheet), 0.4, "Match this device follows the Mac's dark mode")
    }
}
