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
        app.buttons["actionsDrawer"].tap()
        XCTAssertTrue(app.buttons["exportMarkdown"].waitForExistence(timeout: 5))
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

    func testMigrationDrawersAndCodeIndex() {
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        app.launchEnvironment["CANON_TEST_LEGACY_MARKDOWN"] = """
        # Relative addresses

        A **relative URL** points to a resource within the same site.

        ```html
        <img src="/assets/photo.jpg" alt="A photograph">
        ```

        To make it absolute, resolve it against a base address.

        ```javascript
        const url = new URL("/assets/photo.jpg", "https://example.com");
        console.log(url.href);
        ```
        """
        app.launch()
        let codeEditors = app.textViews.matching(identifier: "codeEditor")
        XCTAssertTrue(codeEditors.firstMatch.waitForExistence(timeout: 8))
        XCTAssertGreaterThan(codeEditors.element(boundBy: 1).frame.height,
                             codeEditors.firstMatch.frame.height + 12)
        record("Editor")
        app.buttons["notebookDrawer"].tap()
        XCTAssertTrue(app.buttons["All notes"].waitForExistence(timeout: 5))
        record("Notebook drawer")
        app.buttons["All notes"].tap()
        XCTAssertTrue(app.buttons["noteRow-Untitled"].waitForExistence(timeout: 5))
        app.buttons["notebookBack"].tap()
        app.buttons["Search"].tap()
        let search = app.textFields["searchNotes"]
        search.tap()
        search.typeText("photograph")
        XCTAssertTrue(app.buttons["noteRow-Untitled"].exists)
        app.buttons["noteRow-Untitled"].tap()

        app.buttons["actionsDrawer"].tap()
        XCTAssertTrue(app.buttons["Code blocks"].waitForExistence(timeout: 5))
        record("Actions drawer")
        app.buttons["Code blocks"].tap()
        XCTAssertEqual(app.buttons.matching(identifier: "jumpToCode").count, 2)
        app.buttons.matching(identifier: "indexCopyCode").firstMatch.tap()
        app.buttons.matching(identifier: "jumpToCode").firstMatch.tap()
        XCTAssertTrue(app.textViews.matching(identifier: "codeEditor").firstMatch.waitForExistence(timeout: 5))
    }

    func testDeleteUndoRedoAndFormatting() {
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        app.launch()
        let prose = app.textViews["proseEditor"]
        XCTAssertTrue(prose.waitForExistence(timeout: 8))
        prose.tap()
        let continueTyping = app.buttons["Continue"]
        if continueTyping.waitForExistence(timeout: 2) { continueTyping.tap() }
        app.buttons["formatText"].tap()
        XCTAssertTrue(app.buttons["Inline"].waitForExistence(timeout: 8))
        app.buttons["Inline"].tap()
        app.buttons["Bold"].tap()
        prose.typeText("Draft")
        XCTAssertEqual(prose.value as? String, "Draft")
        app.buttons["insertCodeBlock"].tap()
        XCTAssertTrue(app.textViews["codeEditor"].waitForExistence(timeout: 5))
        app.textViews["codeEditor"].typeText(XCUIKeyboardKey.delete.rawValue)
        XCTAssertTrue(app.textViews["codeEditor"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(prose.waitForExistence(timeout: 5))
        app.buttons["editorUndo"].tap()
        XCTAssertTrue(app.textViews["codeEditor"].waitForExistence(timeout: 5))
        app.buttons["editorRedo"].tap()
        XCTAssertTrue(app.textViews["codeEditor"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(prose.waitForExistence(timeout: 5))
    }



    func testCompactDrawersAndSourceRoundTrip() {
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        app.launchEnvironment["CANON_TEST_LEGACY_MARKDOWN"] = "<u>Underlined</u> and **bold**"
        app.launch()
        let prose = app.textViews["proseEditor"]
        XCTAssertTrue(prose.waitForExistence(timeout: 8))
        XCTAssertEqual(prose.value as? String, "Underlined and bold")
        app.buttons["notebookDrawer"].tap()
        let newFolder = app.buttons["New folder"]
        XCTAssertTrue(newFolder.waitForExistence(timeout: 5))
        XCTAssertTrue((250...280).contains(newFolder.frame.width))
        XCTAssertLessThan(newFolder.frame.maxY, app.frame.maxY * 0.70)
        record("Notebook compact")
        app.buttons["closeDrawer"].tap()

        app.buttons["actionsDrawer"].tap()
        XCTAssertTrue(app.buttons["Rename note"].waitForExistence(timeout: 5))
        XCTAssertTrue((250...280).contains(app.buttons["Rename note"].frame.width))
        record("Actions compact")
        app.buttons["Markdown source"].tap()
        let source = app.textViews["markdownSource"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertEqual(source.value as? String, "<u>Underlined</u> and **bold**")
        app.buttons["saveMarkdownSource"].tap()
        XCTAssertTrue(prose.waitForExistence(timeout: 5))
        XCTAssertEqual(prose.value as? String, "Underlined and bold")

        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        app.buttons["actionsDrawer"].tap()
        XCTAssertTrue(app.buttons["Rename note"].waitForExistence(timeout: 5))
        XCTAssertTrue((250...280).contains(app.buttons["Rename note"].frame.width))
        app.buttons["closeDrawer"].tap()
    }
    private func record(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

}
