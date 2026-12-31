import Foundation

enum NoteFormatting: String, CaseIterable, Identifiable {
    case bold, italic, underline, strikethrough, title, heading, subheading, blockquote
    case bulletedList, numberedList, checklist, divider, inlineCode

    var id: Self { self }
    var label: String {
        switch self {
        case .bold: return "Bold"
        case .italic: return "Italic"
        case .underline: return "Underline"
        case .strikethrough: return "Strikethrough"
        case .title: return "Title"
        case .heading: return "Heading"
        case .subheading: return "Subheading"
        case .blockquote: return "Blockquote"
        case .bulletedList: return "Bulleted list"
        case .numberedList: return "Numbered list"
        case .checklist: return "Checklist"
        case .divider: return "Divider"
        case .inlineCode: return "Inline code"
        }
    }

    var symbol: String {
        switch self {
        case .bold: return "bold"
        case .italic: return "italic"
        case .underline: return "underline"
        case .strikethrough: return "strikethrough"
        case .title, .heading, .subheading: return "textformat.size"
        case .blockquote: return "quote.opening"
        case .bulletedList: return "list.bullet"
        case .numberedList: return "list.number"
        case .checklist: return "checklist"
        case .divider: return "minus"
        case .inlineCode: return "chevron.left.forwardslash.chevron.right"
        }
    }

    var isInline: Bool {
        switch self {
        case .bold, .italic, .underline, .strikethrough, .inlineCode: return true
        default: return false
        }
    }

    func marker(number: Int) -> String {
        switch self {
        case .title: return "# "
        case .heading: return "## "
        case .subheading: return "### "
        case .blockquote: return "> "
        case .bulletedList: return "- "
        case .numberedList: return "\(number). "
        case .checklist: return "- [ ] "
        default: return ""
        }
    }

    /// Apply formatting using source coordinates for model callers.
    func apply(to source: String, selection: NSRange) -> (text: String, selection: NSRange) {
        let layout = ProseMarkup(source)
        let change = layout.formatted(self, range: layout.displayRange(selection))
        return (change.text, ProseMarkup(change.text).sourceRange(change.selection))
    }

    static let linePrefix = #"^(?:#{1,6}[ \t]+|>[ \t]*|[-+*][ \t]+\[[ xX]\][ \t]+|[-+*][ \t]+|\d+[.)][ \t]+)"#

    static func plain(_ source: String) -> String {
        ProseMarkup(source).text
    }
}
