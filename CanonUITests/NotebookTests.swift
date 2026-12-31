import XCTest

final class NotebookTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testFenceTypingCopyReturnAndRelaunch() {
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        app.launch()
        let prose = app.textViews.matching(identifier: "proseEditor")
        XCTAssertTrue(prose.firstMatch.waitForExistence(timeout: 8))
        prose.firstMatch.tap()
        prose.firstMatch.typeText("Example\n")
        prose.firstMatch.typeText("`")
        prose.firstMatch.typeText("`")
        prose.firstMatch.typeText("`")
        let language = app.textFields["fenceLanguage"]
        XCTAssertTrue(language.waitForExistence(timeout: 5))
        language.typeText("swift\n")

        let code = app.textViews["codeEditor"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        code.typeText("let answer = 42")
        XCTAssertEqual(code.value as? String, "let answer = 42")
        XCTAssertTrue(app.buttons["copyCode"].isEnabled)
        app.buttons["copyCode"].tap()

        code.typeText("\n")
        code.typeText("`")
        code.typeText("`")
        code.typeText("`")
        let following = prose.element(boundBy: 1)
        XCTAssertTrue(following.waitForExistence(timeout: 5))
        following.typeText("Back to prose.")
        XCTAssertEqual(following.value as? String, "Back to prose.")
        XCTAssertEqual(code.value as? String, "let answer = 42")

        app.terminate()
        app.launch()
        XCTAssertTrue(code.waitForExistence(timeout: 8))
        XCTAssertEqual(code.value as? String, "let answer = 42")
        XCTAssertEqual(following.value as? String, "Back to prose.")
        XCTAssertTrue(app.buttons["exportMarkdown"].exists)
    }

    func testToolbarCreatesEditableCode() {
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        app.launch()
        let insert = app.buttons["insertCodeBlock"]
        XCTAssertTrue(insert.waitForExistence(timeout: 8))
        insert.tap()
        let code = app.textViews["codeEditor"]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        code.typeText("hello")
        XCTAssertEqual(code.value as? String, "hello")
        app.buttons["exitCodeBlock"].tap()
        let prose = app.textViews["proseEditor"]
        XCTAssertTrue(prose.waitForExistence(timeout: 5))
        prose.typeText("next")
        XCTAssertEqual(prose.value as? String, "next")
    }
}
