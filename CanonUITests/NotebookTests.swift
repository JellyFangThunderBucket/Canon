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
        XCTAssertTrue(app.buttons["libraryNewNote"].exists)
        record("Note library")
        app.buttons["returnToEditor"].tap()
        app.buttons["notebookDrawer"].tap()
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
        record("Formatting submenu")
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
        let notebookButton = app.buttons["notebookDrawer"]
        let toolbarBottom = notebookButton.frame.maxY
        notebookButton.tap()
        let newFolder = app.buttons["New folder"]
        XCTAssertTrue(newFolder.waitForExistence(timeout: 5))
        XCTAssertTrue((250...280).contains(newFolder.frame.width))
        XCTAssertLessThan(newFolder.frame.maxY, app.frame.maxY * 0.70)
        XCTAssertGreaterThan(newFolder.frame.minX, app.frame.minX)
        XCTAssertGreaterThan(app.staticTexts["Notebook"].frame.minY, toolbarBottom)
        record("Notebook floating")
        let recent = app.buttons["Recent notes"]
        let recentBottom = recent.frame.maxY
        recent.tap()
        let noteRow = app.buttons["noteRow-Untitled"]
        XCTAssertTrue(noteRow.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["All notes"].exists)
        XCTAssertGreaterThan(noteRow.frame.minX, newFolder.frame.minX)
        XCTAssertLessThan(noteRow.frame.minY, recentBottom + 44)
        record("Notebook submenu")
        app.buttons["closeDrawer"].tap()

        app.buttons["actionsDrawer"].tap()
        XCTAssertTrue(app.buttons["Rename note"].waitForExistence(timeout: 5))
        XCTAssertTrue((250...280).contains(app.buttons["Rename note"].frame.width))
        XCTAssertLessThan(app.buttons["Rename note"].frame.maxX, app.frame.maxX)
        record("Actions floating")
        app.buttons["Markdown source"].tap()
        let source = app.textViews["markdownSource"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(source.frame.height, app.frame.height / 2)
        record("Full screen Markdown source")
        XCTAssertEqual(source.value as? String, "<u>Underlined</u> and **bold**")
        source.tap()
        let continueTyping = app.buttons["Continue"]
        if continueTyping.exists { continueTyping.tap() }
        source.typeText("\n~~done~~")
        XCTAssertTrue((source.value as? String)?.contains("~~done~~") == true)
        app.buttons["saveMarkdownSource"].tap()
        XCTAssertTrue(prose.waitForExistence(timeout: 5))
        let visible = prose.value as? String ?? ""
        XCTAssertTrue(visible.contains("done"))
        XCTAssertFalse(visible.contains("~~"))

        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        app.buttons["actionsDrawer"].tap()
        XCTAssertTrue(app.buttons["Rename note"].waitForExistence(timeout: 5))
        XCTAssertTrue((250...280).contains(app.buttons["Rename note"].frame.width))
        app.buttons["closeDrawer"].tap()
    }


    func testFolderRenamingNoteCreationAndRecovery() {
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        app.launchEnvironment["CANON_TEST_LEGACY_MARKDOWN"] = "Existing note"
        app.launch()

        app.buttons["notebookDrawer"].tap()
        app.buttons["New folder"].tap()
        commitName("Drafts", in: app)
        XCTAssertTrue(app.buttons["Rename folder"].waitForExistence(timeout: 5))
        app.buttons["Rename folder"].tap()
        commitName("Projects", replacing: "Drafts", in: app)
        app.buttons["New note in folder"].tap()
        XCTAssertTrue(app.textViews["proseEditor"].waitForExistence(timeout: 5))
        app.buttons["actionsDrawer"].tap()
        app.buttons["Rename note"].tap()
        commitName("Release", replacing: "Untitled", in: app)
        if app.buttons["closeDrawer"].exists { app.buttons["closeDrawer"].tap() }
        XCTAssertTrue(app.staticTexts["Release"].waitForExistence(timeout: 5))

        app.buttons["actionsDrawer"].tap()
        let trash = app.buttons["Move to Trash"]
        if !trash.isHittable { app.swipeUp() }
        trash.tap()
        app.buttons["notebookDrawer"].tap()
        app.buttons["Trash"].tap()
        app.buttons["restoreNote"].tap()
        XCTAssertTrue(app.staticTexts["Release"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Release"].waitForExistence(timeout: 8))
    }



    func testLanguageContextualMenuAndDarkAppearance() {
        defer { XCUIDevice.shared.orientation = .portrait }
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        app.launchEnvironment["CANON_TEST_LEGACY_MARKDOWN"] = "Text\n```text\n  original  \n```"
        app.launch()
        let code = app.textViews["codeEditor"]
        XCTAssertTrue(code.waitForExistence(timeout: 8))
        app.buttons["codeBlockActions"].tap()
        let changeLanguage = app.buttons["Change language"]
        XCTAssertTrue(changeLanguage.waitForExistence(timeout: 5))
        record("Code contextual menu")
        changeLanguage.tap()
        let input = app.alerts.textFields.firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "swift")
        app.alerts.buttons["Done"].tap()
        XCTAssertEqual(app.buttons["codeLanguage"].label, "Swift")
        XCTAssertEqual(code.value as? String, "  original  ")

        XCUIDevice.shared.orientation = .landscapeLeft
        app.buttons["codeBlockActions"].tap()
        XCTAssertTrue(changeLanguage.waitForExistence(timeout: 5))
        XCTAssertTrue(app.frame.contains(changeLanguage.frame))
        record("Landscape code contextual menu")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.75)).tap()
        XCUIDevice.shared.orientation = .portrait

        app.buttons["actionsDrawer"].tap()
        let settings = app.buttons["Settings"]
        if !settings.isHittable { app.swipeUp() }
        settings.tap()
        XCTAssertFalse(app.buttons["closeDrawer"].exists)
        let dark = app.buttons["Dark"]
        XCTAssertTrue(dark.waitForExistence(timeout: 5))
        dark.tap()
        XCTAssertTrue(dark.isSelected)
        record("Dark settings")
        app.buttons["Light"].tap()
        XCTAssertTrue(app.buttons["Light"].isSelected)
        app.buttons["closePanel"].tap()
    }

    func testConsecutiveDeletesAndEmptyTrashConfirmation() {
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        app.launchEnvironment["CANON_TEST_LEGACY_MARKDOWN"] = "Keep this note"
        app.launch()
        for _ in 0..<4 {
            app.buttons["noteLibrary"].tap()
            app.buttons["libraryNewNote"].tap()
            app.buttons["actionsDrawer"].tap()
            let trash = app.buttons["Move to Trash"]
            if !trash.isHittable { app.swipeUp() }
            trash.tap()
        }

        app.buttons["notebookDrawer"].tap()
        app.buttons["Trash"].tap()
        let delete = app.buttons.matching(identifier: "deleteTrashedNote")
        XCTAssertTrue(delete.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(delete.count, 4)
        record("Trash library")
        for remaining in [3, 2] {
            delete.firstMatch.tap()
            app.alerts.buttons["Delete permanently"].tap()
            XCTAssertEqual(delete.count, remaining)
        }
        app.buttons["Empty Trash"].tap()
        app.alerts.buttons["Cancel"].tap()
        XCTAssertEqual(delete.count, 2)
        app.buttons["Empty Trash"].tap()
        app.alerts.buttons["Empty Trash"].tap()
        XCTAssertTrue(app.staticTexts["Trash is empty."].waitForExistence(timeout: 5))
        app.buttons["returnToEditor"].tap()
        XCTAssertEqual(app.textViews["proseEditor"].value as? String, "Keep this note")
    }

    func testCodeWrapPersistsWhenReopeningAndRelaunching() {
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        let value = String(repeating: "abcdefghij", count: 16)
        app.launchEnvironment["CANON_TEST_LEGACY_MARKDOWN"] = "```text\n\(value)\n```"
        app.launch()
        let code = app.textViews["codeEditor"]
        XCTAssertTrue(code.waitForExistence(timeout: 8))
        let unwrappedHeight = code.frame.height
        app.buttons["actionsDrawer"].tap()
        let settings = app.buttons["Settings"]
        if !settings.isHittable { app.swipeUp() }
        settings.tap()
        app.switches["Wrap long code lines"].tap()
        app.buttons["closePanel"].tap()
        XCTAssertGreaterThan(code.frame.height, unwrappedHeight + 16)

        app.buttons["noteLibrary"].tap()
        app.buttons["noteRow-Untitled"].tap()
        XCTAssertGreaterThan(code.frame.height, unwrappedHeight + 16)
        app.terminate()
        app.launch()
        XCTAssertTrue(code.waitForExistence(timeout: 8))
        XCTAssertGreaterThan(code.frame.height, unwrappedHeight + 16)
        XCTAssertEqual(code.value as? String, value)
    }

    func testCommandMenuAppliesAndCancelsWithoutReplacingKeyboard() {
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        app.launch()
        let prose = app.textViews["proseEditor"]
        XCTAssertTrue(prose.waitForExistence(timeout: 8))
        if !app.keyboards.firstMatch.exists { prose.tap() }
        let continueTyping = app.buttons["Continue"]
        if continueTyping.exists { continueTyping.tap() }
        let commands = app.buttons["editorCommands"]
        commands.tap()
        XCTAssertTrue(app.buttons["Underline"].waitForExistence(timeout: 5))
        record("Keyboard command menu")
        app.buttons["Underline"].tap()
        prose.typeText("Kept")
        XCTAssertEqual(prose.value as? String, "Kept")
        XCTAssertFalse(app.buttons["Underline"].exists)
        commands.tap()
        let cancel = app.buttons["Cancel"]
        if !cancel.isHittable { app.scrollViews["paperMenu"].swipeUp() }
        cancel.tap()
        XCTAssertFalse(cancel.exists)
        app.buttons["actionsDrawer"].tap()
        app.buttons["Markdown source"].tap()
        XCTAssertEqual(app.textViews["markdownSource"].value as? String, "<u>Kept</u>")
    }

    func testPhysicalKeyEventsRunNativeShortcuts() {
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        app.launchEnvironment["CANON_TEST_LEGACY_MARKDOWN"] = "Original note"
        app.launch()

        let prose = app.textViews["proseEditor"].firstMatch
        XCTAssertTrue(prose.waitForExistence(timeout: 8))
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 6))
        let continueTyping = app.buttons["Continue"]
        if continueTyping.exists { continueTyping.tap() }

        app.typeKey("b", modifierFlags: .command)
        prose.typeText("Bold")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertNotEqual(prose.value as? String, "Bold")
        app.typeKey("z", modifierFlags: [.command, .shift])
        XCTAssertEqual(prose.value as? String, "Bold")

        app.typeKey("k", modifierFlags: .command)
        XCTAssertTrue(app.textViews["codeEditor"].waitForExistence(timeout: 5))
        app.typeKey("k", modifierFlags: .command)
        XCTAssertTrue(app.buttons["insertCodeBlock"].waitForExistence(timeout: 5))

        app.typeKey("f", modifierFlags: .command)
        XCTAssertTrue(app.textFields["findInNote"].waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.textFields["findInNote"].waitForNonExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(app.buttons["closeDrawer"].waitForNonExistence(timeout: 5))

        app.typeKey("d", modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["Untitled copy"].waitForExistence(timeout: 5))
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(app.buttons["closePanel"].waitForExistence(timeout: 5))
        app.buttons["closePanel"].tap()
        app.buttons["actionsDrawer"].tap()
        app.buttons["Markdown source"].tap()
        let source = app.textViews["markdownSource"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertTrue((source.value as? String)?.contains("**Bold**") == true)
    }
    private func commitName(_ value: String, replacing old: String = "", in app: XCUIApplication) {
        let input = app.textFields["nameEntry"]
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.tap()
        let quickPath = app.buttons["Continue"]
        if quickPath.exists { quickPath.tap() }
        input.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + value)
        app.buttons["Save"].tap()
    }
    private func record(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

}
