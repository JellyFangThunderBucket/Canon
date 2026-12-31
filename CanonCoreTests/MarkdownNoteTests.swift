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
