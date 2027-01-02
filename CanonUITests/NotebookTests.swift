import XCTest

final class NotebookTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testWritingVatDescentAndEditingSurviveRelaunch() {
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        app.launchEnvironment["CANON_TEST_LEGACY_MARKDOWN"] =
            "First line.\n\n```swift\nlet count = 1\n```"
        app.launch()

        let vats = app.buttons["writingVats"]
        XCTAssertTrue(vats.waitForExistence(timeout: 8))
        vats.tap()
        let indigo = app.buttons["vat-indigo"]
        XCTAssertTrue(indigo.waitForExistence(timeout: 5))
        indigo.tap()
        record("Vat surface")
        let depth = app.staticTexts["vatDepth"]
        XCTAssertEqual(depth.label, "Depth 0%")
        app.swipeUp()
        let dove = NSPredicate(format: "label != %@", "Depth 0%")
        expectation(for: dove, evaluatedWith: depth)
        waitForExpectations(timeout: 5)
        record("Indigo descent")

        let motion = app.buttons["vatMotion"]
        let canPause = motion.exists
        if canPause {
            if motion.label == "Resume motion" { motion.tap() }
            motion.tap()
            XCTAssertEqual(motion.label, "Resume motion")
        }

        app.buttons["writeInVat"].tap()
        XCTAssertEqual(vats.value as? String, "Indigo")
        let prose = app.textViews.matching(identifier: "proseEditor").firstMatch
        XCTAssertTrue(prose.waitForExistence(timeout: 5))
        prose.tap()
        let keyboardIntroduction = app.buttons["Continue"]
        if keyboardIntroduction.exists { keyboardIntroduction.tap() }
        prose.typeText("A thought.")
        XCTAssertTrue((prose.value as? String)?.contains("A thought.") == true)
        XCTAssertEqual(app.textViews["codeEditor"].value as? String, "let count = 1")
        record("Writing in Indigo")

        app.terminate()
        app.launch()
        XCTAssertTrue(vats.waitForExistence(timeout: 8))
        XCTAssertEqual(vats.value as? String, "Indigo")
        XCTAssertTrue((prose.value as? String)?.contains("A thought.") == true)
        vats.tap()
        if canPause {
            XCTAssertEqual(motion.label, "Resume motion")
            motion.tap()
        }
        app.buttons["usePlainPaper"].tap()
        XCTAssertEqual(vats.value as? String, "Paper")
        XCTAssertEqual(app.textViews["codeEditor"].value as? String, "let count = 1")

        app.buttons["actionsDrawer"].tap()
        let trash = app.buttons["Move to Trash"]
        XCTAssertTrue(trash.waitForExistence(timeout: 5))
        trash.tap()
        XCTAssertTrue(app.staticTexts["No open note"].waitForExistence(timeout: 5))
        vats.tap()
        app.buttons["writeInVat"].tap()
        XCTAssertTrue(prose.waitForExistence(timeout: 5))
        XCTAssertFalse(app.textViews["codeEditor"].exists)
        vats.tap()
        app.buttons["usePlainPaper"].tap()
    }

    func testLibraryReservesTwoPreviewLinesForEveryNote() {
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        app.launchEnvironment["CANON_TEST_LEGACY_MARKDOWN"] =
            "This note has a longer preview. The preview fills two lines, but the row height matches a short note or one that hasn’t been written yet."
        app.launch()

        let library = app.buttons["noteLibrary"]
        let newNote = app.buttons["libraryNewNote"]
        let rows = app.buttons.matching(identifier: "noteRow-Untitled")
        XCTAssertTrue(library.waitForExistence(timeout: 8))
        library.tap()
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
        let referenceHeight = rows.firstMatch.frame.height

        newNote.tap()
        let prose = app.textViews["proseEditor"]
        XCTAssertTrue(prose.waitForExistence(timeout: 5))
        let keyboardIntroduction = app.buttons["Continue"]
        if keyboardIntroduction.exists { keyboardIntroduction.tap() }
        prose.typeText("Short note.")
        XCTAssertEqual(prose.value as? String, "Short note.")
        library.tap()

        newNote.tap()
        XCTAssertTrue(prose.waitForExistence(timeout: 5))
        library.tap()

        XCTAssertTrue(rows.element(boundBy: 2).waitForExistence(timeout: 5))
        XCTAssertEqual(rows.count, 3)
        for row in rows.allElementsBoundByIndex {
            XCTAssertEqual(row.frame.height, referenceHeight, accuracy: 0.5)
        }
        record("Even note rows")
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
        app.buttons["Share & export"].tap()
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

    func testLibrarySearchAndPageOutline() {
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        app.launchEnvironment["CANON_TEST_LEGACY_MARKDOWN"] = """
        # Relative addresses

        A **relative URL** points to a resource within the same site.

        ```html
        <img src="/assets/photo.jpg" alt="A photograph">
        ```

        ## Resolve an address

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
        app.buttons["noteLibrary"].tap()
        XCTAssertTrue(app.buttons["noteRow-Untitled"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["libraryNewNote"].exists)
        record("Note library")
        let search = app.textFields["searchNotes"]
        search.tap()
        search.typeText("photograph")
        XCTAssertTrue(app.buttons["noteRow-Untitled"].exists)
        app.buttons["noteRow-Untitled"].tap()

        app.buttons["actionsDrawer"].tap()
        XCTAssertTrue(app.buttons["On this page"].waitForExistence(timeout: 5))
        record("Note actions")
        app.buttons["On this page"].tap()
        let headings = app.buttons.matching(identifier: "outlineHeading")
        XCTAssertTrue(headings.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(headings.count, 2)
        XCTAssertEqual(app.buttons.matching(identifier: "jumpToCode").count, 2)
        record("On this page")
        app.buttons.matching(identifier: "indexCopyCode").firstMatch.tap()
        headings.element(boundBy: 1).tap()
        XCTAssertTrue(app.textViews.matching(identifier: "codeEditor").firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.keyboards.firstMatch.exists)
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



    func testOneRecentFilterAndSourceRoundTrip() {
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        app.launchEnvironment["CANON_TEST_LEGACY_MARKDOWN"] = "<u>Underlined</u> and **bold**"
        app.launch()
        let prose = app.textViews["proseEditor"]
        XCTAssertTrue(prose.waitForExistence(timeout: 8))
        XCTAssertEqual(prose.value as? String, "Underlined and bold")
        app.buttons["noteLibrary"].tap()
        app.buttons["browseNotes"].tap()
        let recent = app.buttons.matching(NSPredicate(format: "label == %@", "Recently opened"))
        XCTAssertTrue(recent.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(recent.count, 1)
        record("Browse notes")
        recent.firstMatch.tap()
        XCTAssertTrue(app.buttons["noteRow-Untitled"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["browseNotes"].label, "Recently opened")
        app.buttons["returnToEditor"].tap()

        app.buttons["actionsDrawer"].tap()
        XCTAssertTrue(app.buttons["Rename note"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Recently opened"].exists)
        XCTAssertFalse(app.buttons["Settings"].exists)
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
        XCTAssertTrue(app.frame.contains(app.buttons["closeActionsPanel"].frame))
        app.buttons["closeActionsPanel"].tap()
    }


    func testFolderRenamingNoteCreationAndRecovery() {
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        app.launchEnvironment["CANON_TEST_LEGACY_MARKDOWN"] = "Existing note"
        app.launch()

        app.buttons["noteLibrary"].tap()
        app.buttons["browseNotes"].tap()
        app.buttons["New folder"].tap()
        commitName("Drafts", in: app)
        XCTAssertTrue(app.buttons["browseNotes"].waitForExistence(timeout: 5))
        app.buttons["browseNotes"].tap()
        app.buttons["Rename folder"].tap()
        commitName("Projects", replacing: "Drafts", in: app)
        XCTAssertTrue(app.buttons["libraryNewNote"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["browseNotes"].label, "Projects")
        app.buttons["libraryNewNote"].tap()
        XCTAssertTrue(app.textViews["proseEditor"].waitForExistence(timeout: 5))
        app.buttons["actionsDrawer"].tap()
        app.buttons["Rename note"].tap()
        commitName("Release", replacing: "Untitled", in: app)
        XCTAssertTrue(app.staticTexts["Release"].waitForExistence(timeout: 5))

        app.buttons["actionsDrawer"].tap()
        let trash = app.buttons["Move to Trash"]
        if !trash.isHittable { app.swipeUp() }
        trash.tap()
        app.buttons["noteLibrary"].tap()
        app.buttons["browseNotes"].tap()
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

        app.buttons["noteLibrary"].tap()
        app.buttons["librarySettings"].tap()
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

        app.buttons["noteLibrary"].tap()
        app.buttons["browseNotes"].tap()
        app.buttons["Trash"].tap()
        let delete = app.buttons.matching(identifier: "deleteTrashedNote")
        XCTAssertTrue(delete.firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(delete.count, 4)
        record("Trash library")
        let confirm = app.buttons["confirmTrashDeletion"]
        for remaining in [3, 2] {
            delete.firstMatch.tap()
            XCTAssertTrue(confirm.waitForExistence(timeout: 5))
            confirm.tap()
            XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
            XCTAssertEqual(delete.count, remaining)
        }
        app.buttons["Empty Trash"].tap()
        app.buttons["cancelTrashDeletion"].tap()
        XCTAssertEqual(delete.count, 2)
        app.buttons["Empty Trash"].tap()
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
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
        app.buttons["noteLibrary"].tap()
        app.buttons["librarySettings"].tap()
        app.switches["Wrap long code lines"].tap()
        app.buttons["closePanel"].tap()
        app.buttons["returnToEditor"].tap()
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

    func testKeyboardAndEditorShareOneActionsSheet() {
        let app = XCUIApplication()
        app.launchEnvironment["CANON_TEST_NOTE_ID"] = UUID().uuidString
        app.launch()
        let prose = app.textViews["proseEditor"]
        XCTAssertTrue(prose.waitForExistence(timeout: 8))
        if !app.keyboards.firstMatch.exists { prose.tap() }
        let continueTyping = app.buttons["Continue"]
        if continueTyping.exists { continueTyping.tap() }
        let commands = app.buttons["editorCommands"]
        record("Writing toolbar")
        commands.tap()
        let find = app.buttons["Find in note"]
        XCTAssertTrue(find.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Underline"].exists)
        XCTAssertFalse(app.buttons["Recently opened"].exists)
        app.buttons["closeActionsPanel"].tap()

        let format = app.buttons["formatText"]
        XCTAssertTrue(format.waitForExistence(timeout: 5))
        format.tap()
        app.buttons["Inline"].tap()
        app.buttons["Underline"].tap()
        prose.typeText("Kept")
        XCTAssertEqual(prose.value as? String, "Kept")
        app.buttons["actionsDrawer"].tap()
        XCTAssertTrue(find.waitForExistence(timeout: 5))
        app.buttons["Markdown source"].tap()
        let source = app.textViews["markdownSource"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertEqual(source.value as? String, "<u>Kept</u>")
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

        prose.typeText("Draft")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertNotEqual(prose.value as? String, "Draft")
        app.typeKey("z", modifierFlags: [.command, .shift])
        XCTAssertEqual(prose.value as? String, "Draft")

        app.typeKey("k", modifierFlags: .command)
        XCTAssertTrue(app.textViews["codeEditor"].waitForExistence(timeout: 5))
        app.typeKey("k", modifierFlags: .command)
        XCTAssertTrue(app.buttons["insertCodeBlock"].waitForExistence(timeout: 5))

        app.typeKey("f", modifierFlags: .command)
        XCTAssertTrue(app.textFields["findInNote"].waitForExistence(timeout: 5))
        app.buttons["closeActionsPanel"].tap()

        app.typeKey("d", modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["Untitled copy"].waitForExistence(timeout: 5))
        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(app.buttons["closePanel"].waitForExistence(timeout: 5))
        app.buttons["closePanel"].tap()
        app.buttons["actionsDrawer"].tap()
        app.buttons["Markdown source"].tap()
        let source = app.textViews["markdownSource"]
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertEqual(source.value as? String, "Draft\n```\n```\n")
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
