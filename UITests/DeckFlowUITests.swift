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
        app.buttons["saveDeckButton"].click()

        // It appears in the library; select it
        let row = deckRow(app, containing: "Linear Algebra")
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        row.click()
        let noCards = app.descendants(matching: .any)["No cards yet"].firstMatch
        if !noCards.waitForExistence(timeout: 5) { print("TREE>>>\n" + app.debugDescription + "\n<<<TREE") }
        XCTAssertTrue(noCards.exists)

        // Saving an empty card is refused with a visible reason
        app.buttons["addCardButton"].firstMatch.click()
        XCTAssertTrue(app.buttons["saveCardButton"].waitForExistence(timeout: 5))
        app.buttons["saveCardButton"].click()
        XCTAssertTrue(app.descendants(matching: .any)["issueList"].firstMatch.waitForExistence(timeout: 5))
        snap(app, "empty-card-editor")

        // Cancel out of the card editor (nothing typed, so no discard prompt)
        app.buttons["Cancel"].firstMatch.click()
        XCTAssertFalse(app.buttons["saveCardButton"].waitForExistence(timeout: 2))

        // Delete the deck from the actions menu
        app.descendants(matching: .any)["deckActionsMenu"].firstMatch.click()
        app.menuItems["Delete Deck…"].firstMatch.click()
        app.sheets.firstMatch.buttons["Delete Deck"].click()

        // It leaves the library
        XCTAssertTrue(app.descendants(matching: .any)["No decks yet"].firstMatch.waitForExistence(timeout: 5))
    }

    @MainActor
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
        app.buttons["saveDeckButton"].click()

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
        let first = app.descendants(matching: .any)["option-1"].firstMatch
        first.click()
        first.typeText("$2$ and $3$")
        let second = app.descendants(matching: .any)["option-2"].firstMatch
        second.click()
        second.typeText("$0$ and $5$")
        app.descendants(matching: .any)["option-3"].firstMatch.click()
        app.descendants(matching: .any)["option-3"].firstMatch.typeText("$1$ and $6$")
        app.descendants(matching: .any)["option-4"].firstMatch.click()
        app.descendants(matching: .any)["option-4"].firstMatch.typeText("Only $6$")
        app.buttons["Mark option 1 as correct"].click()
        snap(app, "3-card-editor")
        app.buttons["saveCardButton"].click()
        XCTAssertFalse(app.buttons["saveCardButton"].waitForExistence(timeout: 3))
        snap(app, "4-deck-detail-with-card")
    }
}
