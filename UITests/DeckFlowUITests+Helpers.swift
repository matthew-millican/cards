import XCTest

/// Steps the UI tests share: building decks and cards, typing into fields in a sheet, and screenshots.
extension DeckFlowUITests {
    /// Deck rows are one combined accessibility element, identified as "deckRow".
    @MainActor
    func deckRow(_ app: XCUIApplication, containing title: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "deckRow")
            .containing(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", title, title)).firstMatch
    }

    @MainActor
    /// Types into a field of the open sheet, scrolling the sheet first if the field is hidden behind its button bar.
    func type(_ text: String, intoField identifier: String, in app: XCUIApplication) {
        let field = app.descendants(matching: .any)[identifier].firstMatch
        scrollIntoView(field, in: app)
        field.click()
        field.typeText(text)
    }

    /// Scrolls the open sheet until `element` is clear of its button bar, so a click reaches it.
    func scrollIntoView(_ element: XCUIElement, in app: XCUIApplication) {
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

    func snap(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func createDeck(_ app: XCUIApplication, title: String) {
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
    func addMultipleChoiceCard(_ app: XCUIApplication, question: String, correct: String, wrong: String) {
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
        XCTAssertTrue(app.buttons["saveButton"].waitForNonExistence(timeout: 3))
    }

    /// How bright the middle of the window is, from 0 (black) to 1 (white).
    func brightness(of window: XCUIElement) -> Double {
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
}
