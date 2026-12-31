import Foundation
import XCTest
@testable import CanonCore

final class FormattingAuditTests: XCTestCase {
    func testEveryCommandProjectsItsResultAndToggles() {
        let expected: [(NoteFormatting, String, String)] = [
            (.bold, "**sample**", "sample"),
            (.italic, "*sample*", "sample"),
            (.underline, "<u>sample</u>", "sample"),
            (.strikethrough, "~~sample~~", "sample"),
            (.title, "# sample", "sample"),
            (.heading, "## sample", "sample"),
            (.subheading, "### sample", "sample"),
            (.blockquote, "> sample", "│ sample"),
            (.bulletedList, "- sample", "• sample"),
            (.numberedList, "1. sample", "1. sample"),
            (.checklist, "- [ ] sample", "☐ sample"),
            (.divider, "---\nsample", "────────────\nsample"),
            (.inlineCode, "`sample`", "sample")
        ]
        XCTAssertEqual(Set(expected.map(\.0)), Set(NoteFormatting.allCases))
        for (command, markdown, visible) in expected {
            let original = ProseMarkup("sample")
            let range = NSRange(location: 0, length: original.text.utf16.count)
            let change = original.formatted(command, range: range)
            XCTAssertEqual(change.text, markdown, command.label)
            let rendered = ProseMarkup(change.text)
            XCTAssertEqual(rendered.text, visible, command.label)
            if command.isInline {
                XCTAssertEqual(rendered.styles(at: 0), [command], command.label)
            } else {
                XCTAssertEqual(rendered.lines.first?.format, command, command.label)
            }
            let toggle = command == .divider ? NSRange(location: 0, length: 1) : change.selection
            XCTAssertEqual(rendered.formatted(command, range: toggle).text, "sample", command.label)
        }
    }

    func testPartialMultilineSelectionAndCompatibleStyles() {
        let original = ProseMarkup("first\nsecond")
        let selection = NSRange(location: 2, length: 7)
        let first = original.formatted(.underline, range: selection)
        XCTAssertEqual(first.text, "fi<u>rst</u>\n<u>sec</u>ond")
        XCTAssertEqual(first.selection, selection)
        let mixed = ProseMarkup(first.text).formatted(.bold, range: NSRange(location: 0, length: 5))
        let visual = ProseMarkup(mixed.text)
        XCTAssertEqual(visual.text, original.text)
        XCTAssertEqual(visual.styles(at: 0), [.bold])
        XCTAssertEqual(visual.styles(at: 2), [.underline, .bold])
        XCTAssertEqual(visual.styles(at: 7), [.underline])
        let numbered = original.formatted(.numberedList, range: selection)
        XCTAssertEqual(numbered.text, "1. first\n2. second")
        XCTAssertEqual(ProseMarkup(numbered.text).formatted(.numberedList, range: numbered.selection).text, original.source)
    }

    func testTypingInsideAndAfterFormattingAndDeletingLastStyledCharacter() {
        for style in NoteFormatting.allCases.filter(\.isInline) {
            let insertion = ProseMarkup("").replacing(NSRange(location: 0, length: 0), with: "Café", typingStyles: [style])
            let more = ProseMarkup(insertion.text).replacing(insertion.selection, with: " 📝", typingStyles: [style])
            let visual = ProseMarkup(more.text)
            XCTAssertEqual(visual.text, "Café 📝", style.label)
            XCTAssertTrue(visual.styles(at: 1).contains(style), style.label)
            let after = visual.replacing(NSRange(location: visual.text.utf16.count, length: 0), with: " end")
            XCTAssertEqual(ProseMarkup(after.text).text, "Café 📝 end", style.label)
            XCTAssertTrue(ProseMarkup(after.text).styles(at: 9).isEmpty, style.label)
            XCTAssertEqual(visual.replacing(NSRange(location: 0, length: visual.text.utf16.count), with: "").text, "", style.label)
        }
    }

    func testCodeIsolationSourceRoundTripAndUnrecognizedMarkup() {
        let source = "# Start\r\n```regex\r\n<u>literal</u> **literal** \\d+\r\n```\r\nAfter <custom>tag</custom>"
        var note = MarkdownNote(source)
        let original = note.blocks[1]
        let ending = ProseMarkup("After <custom>tag</custom>").formatted(.underline, range: NSRange(location: 0, length: 5))
        note.replaceMarkdown("# Start\r\n" + original.content.markdown + ending.text)
        XCTAssertEqual(note.blocks[1], original)
        XCTAssertTrue(note.markdown.contains("<u>After</u> <custom>tag</custom>"))
        XCTAssertEqual(MarkdownNote(note.markdown).markdown, note.markdown)
        XCTAssertEqual(ProseMarkup("`<u>literal</u>`").text, "<u>literal</u>")
        XCTAssertEqual(ProseMarkup("***both***").styles(at: 0), [.bold, .italic])
    }

    func testPasteDiffUnicodeAndProjectionBoundaries() throws {
        let raw = "a <u>🧑🏾‍💻</u> z"
        let projection = ProseMarkup(raw)
        let range = (projection.text as NSString).range(of: "🧑🏾‍💻")
        XCTAssertEqual((raw as NSString).substring(with: projection.sourceRange(range)), "🧑🏾‍💻")
        let other = "a **café** z"
        let diff = try XCTUnwrap(ProseMarkup.difference(from: projection.text, to: other))
        XCTAssertEqual((projection.text as NSString).replacingCharacters(in: diff.range, with: diff.text), other)
        XCTAssertEqual(ProseMarkup(other).text, "a café z")
    }

    func testFormattedPasteAndLiteralDelimiters() {
        let markdown = ProseMarkup.markdownForPaste([
            ("First * item", [.bold]), ("\nSecond", [.underline]), (" text", [])
        ])
        let paste = ProseMarkup(markdown)
        XCTAssertEqual(paste.text, "First * item\nSecond text")
        XCTAssertEqual(paste.styles(at: 0), [.bold])
        XCTAssertEqual(paste.styles(at: 13), [.underline])
        let nested = ProseMarkup("**before ``**`` after**")
        XCTAssertEqual(nested.text, "before ** after")
        XCTAssertEqual(nested.styles(at: 7), [.bold, .inlineCode])
        XCTAssertEqual(ProseMarkup("file_one_two").text, "file_one_two")
    }

    func testParagraphDeletionAndSourceUnicodeNormalization() {
        let projection = ProseMarkup("A\n# B")
        XCTAssertEqual(projection.replacing(NSRange(location: 0, length: 2), with: "").text, "# B")
        var note = MarkdownNote("é")
        let id = note.blocks[0].id
        note.replaceMarkdown("e\u{0301}")
        XCTAssertEqual(note.blocks[0].id, id)
        XCTAssertEqual(Array(note.markdown.utf8), Array("e\u{0301}".utf8))
    }

}
