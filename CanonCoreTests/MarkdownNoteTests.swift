import XCTest
@testable import CanonCore

final class MarkdownNoteTests: XCTestCase {
    func testExactRoundTrips() {
        let examples = [
            "", "A plain note", "# Heading\n\n**bold** and `inline`\n",
            "Intro\r\n```` swift extra\r\n\tlet n = 1  \n\r\n`````  \r\nNext",
            "```\n```", "```\n\n```\n", "```js", "before\n```python\n\tpass\n",
            "A\n```html\n<img src=\"/x\">\n```\n```regex\n\\d+\n```\nB",
            "````\n```\n\n````\n", "Emoji 🧑🏾‍💻\n\n```js\n// 🐈\n```\n",
            "prose ```inline\n ``` indented\n```bad`tag"
        ]
        for source in examples {
            XCTAssertEqual(Array(MarkdownNote(source).markdown.utf8), Array(source.utf8), source)
        }
    }

    func testSeparatesStructuralLineEndingFromCopiedCode() {
        let blocks = MarkdownNote("First\r\n``` js\r\n\tlet x = 2  \r\n\r\n```\nLast").blocks
        XCTAssertEqual(blocks.count, 3)
        guard case .code(let fence) = blocks[1].content else { return XCTFail("Expected a code block") }
        XCTAssertEqual(fence.language, "js")
        XCTAssertEqual(fence.text, "\tlet x = 2  \r\n")
        XCTAssertEqual(fence.closingBreak, "\r\n")
    }

    func testPasteContainingFenceWidensOuterFence() {
        var fence = CodeFence(ticks: "```", info: "md", openingBreak: "\n")
        fence.finish()
        fence.replaceText("An example\n````\n")
        let blocks = MarkdownNote(fence.markdown).blocks
        XCTAssertEqual(blocks.first?.content, .code(fence))
        XCTAssertEqual(fence.ticks, "`````")
    }

    func testEditingAfterClosingFenceWithoutLineEnding() {
        var note = MarkdownNote("```\nx\n```")
        note.blocks[note.blocks.count - 1].content = .prose("Prose")
        XCTAssertEqual(note.markdown, "```\nx\n```\nProse")
    }

    func testClosingLineRulesAndMultibyteCursor() {
        XCTAssertFalse(MarkdownNote.isClosing(" ```"))
        XCTAssertFalse(MarkdownNote.isClosing("```js"))
        XCTAssertTrue(MarkdownNote.isClosing("``` \t"))
        XCTAssertFalse(MarkdownNote.isClosing("```", minimum: 4))
        let before = "🧑🏾‍💻\r\n"
        let parts = MarkdownNote.lines(around: NSRange(location: before.utf16.count + 2, length: 1),
                                       in: before + "```\nNext")
        XCTAssertEqual(parts.before, before)
        XCTAssertEqual(parts.line, "```")
        XCTAssertEqual(parts.ending, "\n")
        XCTAssertEqual(parts.after, "Next")
    }
}

final class NotebookDataTests: XCTestCase {
    func testMigrationIsExactAndRunsOnce() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let legacy = directory.appendingPathComponent("Note.md")
        let original = "Old note 📝\r\n```swift\r\n\tlet value = 42  \r\n```"
        try Data(original.utf8).write(to: legacy)
        var library = try NotebookData.load(from: directory)
        let migrated = try XCTUnwrap(library.current)
        XCTAssertEqual(Array(migrated.document.markdown.utf8), Array(original.utf8))
        let stableBlocks = migrated.document.blocks.map(\.id)
        let other = library.newNote(source: "A second note")
        try library.save(to: directory)
        let restored = try NotebookData.load(from: directory)
        XCTAssertEqual(restored.current?.id, other)
        XCTAssertEqual(restored.notes.first?.document.blocks.map(\.id), stableBlocks)
        XCTAssertEqual(try Data(contentsOf: legacy), Data(original.utf8))
    }

    func testOrganizationAndBackupValidation() throws {
        var library = NotebookData()
        library.folders = [NoteFolder(name: "Reference")]
        let one = library.newNote(source: "A café", folderID: library.folders[0].id)
        library.notes[0].title = "Reading"
        library.notes[0].pinned = true
        let two = library.newNote(source: "Example")
        XCTAssertEqual(library.matching(.search, query: "CAFE").map(\.id), [one])
        XCTAssertEqual(library.matching(.search, query: "Reading").map(\.id), [one])
        XCTAssertEqual(library.matching(.folder(library.folders[0].id)).map(\.id), [one])
        XCTAssertEqual(library.matching(.folder(library.folders[0].id), query: "Café").map(\.id), [one])
        XCTAssertTrue(library.matching(.folder(library.folders[0].id), query: "Example").isEmpty)
        XCTAssertEqual(library.matching(.pinned).map(\.id), [one])
        library.trash(two)
        XCTAssertEqual(library.current?.id, one)
        XCTAssertEqual(library.matching(.trash).map(\.id), [two])
        library.restore(two)
        XCTAssertEqual(library.current?.id, two)
        library.settings.wrapCode = true

        let backup = try NotebookData.decode(library.encoded())
        XCTAssertEqual(backup, library)
        library.merge(backup)
        XCTAssertEqual(library.notes.count, 2)
        library.notes[0].document = MarkdownNote("Newer text")
        library.merge(backup)
        XCTAssertEqual(library.notes.first?.document.markdown, "Newer text")
        XCTAssertTrue(library.notes.contains { $0.document.markdown == "A café" && $0.id != one })
        XCTAssertThrowsError(try NotebookData.decode(Data("{}".utf8)))
        var invalid = backup
        invalid.notes.append(invalid.notes[0])
        XCTAssertThrowsError(try NotebookData.decode(invalid.encoded()))
    }

    func testOutlineUsesVisibleHeadingTextAndIgnoresCode() throws {
        let markdown = "# **Notes** 📝\n\nIntro\n```text\n## Literal heading\n```\n### Follow-up"
        let document = MarkdownNote(markdown)
        XCTAssertEqual(document.headings.map(\.title), ["Notes 📝", "Follow-up"])
        XCTAssertEqual(document.headings.map(\.level), [1, 3])
        XCTAssertEqual(document.headings.map(\.block), [document.blocks[0].id, document.blocks[2].id])
        for heading in document.headings {
            let block = try XCTUnwrap(document.blocks.first { $0.id == heading.block })
            let rendered = ProseMarkup(block.content.markdown)
            let visibleOffset = rendered.displayOffset(heading.range.location)
            let visible = rendered.text as NSString
            XCTAssertTrue(visible.substring(from: visibleOffset).hasPrefix(heading.title))
        }
        XCTAssertEqual(document.markdown, markdown)
    }

    func testLibrarySortingAndPermanentDeletionProtectsLiveNotes() throws {
        var library = NotebookData()
        let pinned = library.newNote(source: "Pinned")
        library.notes[0].pinned = true
        library.notes[0].modified = .distantPast
        let recent = library.newNote(source: "Latest edit")
        let older = library.newNote(source: "Opened most recently")
        library.notes[2].modified = Date(timeIntervalSince1970: 100)
        XCTAssertEqual(library.matching(.all).map(\.id), [pinned, recent, older])
        let discarded = (0..<4).map { library.newNote(source: "Disposable note \($0)") }
        for id in discarded { library.trash(id) }
        for id in discarded.prefix(2) { library.permanentlyDelete(id) }
        library.permanentlyDelete(pinned)
        XCTAssertEqual(Set(library.matching(.trash).map(\.id)), Set(discarded.suffix(2)))
        library.restore(discarded[2])
        library.emptyTrash()
        library.emptyTrash()
        XCTAssertTrue(library.matching(.trash).isEmpty)
        XCTAssertEqual(Set(library.notes.map(\.id)), Set([pinned, recent, older, discarded[2]]))
        XCTAssertEqual(try NotebookData.decode(library.encoded()), library)
    }

    func testBlockDuplicationDeletionAndExactCopyText() throws {
        let document = MarkdownNote("Above\n```sh\n\tpwd  \n```\nBelow")
        let block = document.blocks[1]
        guard case .code(let fence) = block.content else { return XCTFail("Missing code block") }
        XCTAssertEqual(fence.text, "\tpwd  ")
        var edited = document
        let duplicate = try XCTUnwrap(edited.duplicateCode(block.id))
        XCTAssertNotEqual(duplicate, block.id)
        XCTAssertEqual(edited.blocks[2].content, .code(fence))
        edited.removeCode(duplicate)
        XCTAssertEqual(edited, document)
        edited.removeCode(block.id)
        XCTAssertEqual(edited.markdown, "Above\nBelow")
    }

    func testFormattingAndFind() {
        let selection = NSRange(location: 2, length: 4)
        let bold = NoteFormatting.bold.apply(to: "A note", selection: selection)
        XCTAssertEqual(bold.text, "A **note**")
        XCTAssertEqual(NoteFormatting.bold.apply(to: bold.text, selection: bold.selection).text, "A note")
        let checklist = NoteFormatting.checklist.apply(to: "first\nsecond", selection: NSRange(location: 0, length: 12))
        XCTAssertEqual(checklist.text, "- [ ] first\n- [ ] second")
        let source = "- [x] Done\n\n<u>Underlined</u>\n\n```text\n  A Café  \n```"
        let document = MarkdownNote(source)
        XCTAssertTrue(document.plainText.contains("☑ Done"))
        XCTAssertTrue(document.plainText.contains("\nUnderlined\n"))
        XCTAssertTrue(document.plainText.contains("  A Café  "))
        XCTAssertEqual(document.matches("cafe").first?.block, document.blocks[1].id)
        XCTAssertEqual(document.markdown, source)
    }

    func testExportedBytesAndBackupFile() throws {
        let source = "Plain 📝\r\n```text\r\n\twhitespace  \r\n```"
        var notebook = NotebookData()
        notebook.newNote(source: source)
        let markdown = try NotebookExport.write(Data(source.utf8), name: "Kanōn / note", extension: "md")
        defer { try? FileManager.default.removeItem(at: markdown.deletingLastPathComponent()) }
        XCTAssertEqual(markdown.lastPathComponent, "Kanon - note.md")
        XCTAssertEqual(try Data(contentsOf: markdown), Data(source.utf8))
        let backup = try NotebookExport.write(notebook.encoded(), name: "Backup", extension: "json")
        defer { try? FileManager.default.removeItem(at: backup.deletingLastPathComponent()) }
        XCTAssertEqual(try NotebookData.importBackup(from: backup), notebook)
    }

}
