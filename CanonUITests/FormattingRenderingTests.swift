import UIKit
import XCTest

final class FormattingRenderingTests: XCTestCase {
    func testEveryFormattingActionProducesItsUIKitRendering() {
        let settings = EditorSettings()
        let source = "Sample"
        for action in NoteFormatting.allCases {
            let change = ProseMarkup(source).formatted(action, range: NSRange(location: 0, length: 6))
            let projection = ProseMarkup(change.text)
            let rendered = ProseInk.render(projection, settings: settings)
            let body = (rendered.string as NSString).range(of: source)
            XCTAssertNotEqual(body.location, NSNotFound, action.label)
            guard body.location != NSNotFound else { continue }
            let attributes = rendered.attributes(at: body.location, effectiveRange: nil)
            let font = attributes[.font] as? UIFont
            let traits = font?.fontDescriptor.symbolicTraits ?? []
            switch action {
            case .bold: XCTAssertTrue(traits.contains(.traitBold))
            case .italic: XCTAssertTrue(traits.contains(.traitItalic))
            case .underline: XCTAssertEqual(attributes[.underlineStyle] as? Int, NSUnderlineStyle.single.rawValue)
            case .strikethrough:
                XCTAssertEqual(attributes[.strikethroughStyle] as? Int, NSUnderlineStyle.single.rawValue)
            case .title, .heading, .subheading:
                XCTAssertGreaterThan(font?.pointSize ?? 0, Ink.body(settings).pointSize)
                XCTAssertEqual(rendered.string, source)
            case .blockquote, .bulletedList, .numberedList, .checklist:
                XCTAssertGreaterThan((attributes[.paragraphStyle] as? NSParagraphStyle)?.headIndent ?? 0, 0)
                let marker: [NoteFormatting: String] = [.blockquote: "│ ", .bulletedList: "• ",
                                                        .numberedList: "1. ", .checklist: "☐ "]
                XCTAssertEqual(rendered.string, (marker[action] ?? "") + source)
            case .divider: XCTAssertEqual(rendered.string, "────────────\n" + source)
            case .inlineCode:
                XCTAssertEqual(font?.familyName, Ink.code(settings).familyName)
                XCTAssertNotNil(attributes[.backgroundColor])
            }
            if action.isInline { XCTAssertEqual(rendered.string, source, action.label) }
        }
    }

    func testCompatibleStylesAndLiteralCodeUseSeparateRenderingPaths() {
        let settings = EditorSettings()
        let prose = ProseMarkup("<u>**both**</u>")
        let rendered = ProseInk.render(prose, settings: settings)
        XCTAssertEqual(rendered.string, "both")
        XCTAssertEqual(rendered.attribute(.underlineStyle, at: 0, effectiveRange: nil) as? Int, 1)
        XCTAssertTrue((rendered.attribute(.font, at: 0, effectiveRange: nil) as? UIFont)?
            .fontDescriptor.symbolicTraits.contains(.traitBold) == true)
        let code = "<u>literal</u> **literal** ``` \\d+"
        let syntax = Ink.codeAttributes(code, language: "html", settings: settings)
        XCTAssertEqual(syntax.string, code)
        XCTAssertNil(syntax.attribute(.underlineStyle, at: 0, effectiveRange: nil))
    }

    func testURLsAndMarkdownLinksAreEditableText() {
        let source = "https://example.org [link](https://example.org/path)"
        let rendered = ProseInk.render(ProseMarkup(source), settings: EditorSettings())
        XCTAssertEqual(rendered.string, source)
        rendered.enumerateAttribute(.link, in: NSRange(location: 0, length: rendered.length)) { value, _, _ in
            XCTAssertNil(value)
        }
    }
}
