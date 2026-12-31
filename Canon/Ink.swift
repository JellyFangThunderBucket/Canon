import UIKit

enum Ink {
    private static func color(_ light: UInt32, _ dark: UInt32) -> UIColor {
        UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }
    }

    static let paper = color(0xFBF9F1, 0x1C1A19)
    static let surface = color(0xF5F0E7, 0x252122)
    static let codePaper = color(0xF2EDE5, 0x292426)
    static let border = color(0xDDD4C9, 0x483F40)
    static let text = color(0x292321, 0xF1EAE4)
    static let accent = color(0x702632, 0xF1A0B0)
    static let markup = color(0x756762, 0xBAABA7)
    static let keyword = color(0x702632, 0xF3A1C0)
    static let literal = color(0x884121, 0xF4B28D)
    static let number = color(0x315789, 0xA2C7F1)

    static func body(_ settings: EditorSettings) -> UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(for: .systemFont(ofSize: settings.textSize))
    }

    static func code(_ settings: EditorSettings) -> UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(
            for: .monospacedSystemFont(ofSize: settings.codeSize, weight: .regular)
        )
    }

    static let languageNames = [
        "swift": "Swift", "js": "JavaScript", "javascript": "JavaScript", "jsx": "JavaScript",
        "ts": "TypeScript", "typescript": "TypeScript", "tsx": "TypeScript",
        "py": "Python", "python": "Python", "html": "HTML", "xml": "XML",
        "css": "CSS", "json": "JSON", "sh": "Shell", "bash": "Bash", "zsh": "Zsh",
        "c": "C", "cpp": "C++", "java": "Java", "go": "Go", "rs": "Rust", "rust": "Rust",
        "sql": "SQL", "regex": "Regex", "txt": "Plain text", "text": "Plain text",
        "plaintext": "Plain text"
    ]

    private static let strings = #""(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|`(?:\\.|[^`\\])*`"#
    private static let words = #"\b(?:as|async|await|break|case|catch|class|const|continue|def|defer|do|else|enum|export|extends|false|fn|for|from|func|function|guard|if|import|in|interface|let|match|new|nil|None|null|pass|private|public|raise|return|self|static|struct|super|switch|throw|true|try|type|var|void|while|with|yield)\b"#
    private static let numbers = #"\b(?:0[xX][0-9a-fA-F]+|\d+(?:\.\d+)?)\b"#

    static func codeAttributes(_ source: String, language: String, settings: EditorSettings) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        paragraph.defaultTabInterval = ceil(code(settings).pointSize * 0.603 * 4)
        paragraph.tabStops = []
        let result = NSMutableAttributedString(string: source, attributes: [
            .font: code(settings), .foregroundColor: text, .paragraphStyle: paragraph
        ])
        let tag = language.lowercased()
        guard !tag.isEmpty, !["txt", "text", "plaintext"].contains(tag) else { return result }

        let pattern: String
        switch tag {
        case "html", "xml":
            pattern = #"(?<comment><!--[\s\S]*?(?:-->|\z))|(?<literal>"# + strings
                + #")|(?<keyword></?[\w:-]+|/?>)|(?<number>[\w:-]+(?=\s*=))"#
        case "regex", "regexp":
            pattern = #"(?<literal>\[(?:\\.|[^\]\\])*\])|(?<keyword>\\.|[?*+|^$().{}])"#
        case "sql":
            pattern = #"(?<comment>--[^\r\n]*|/\*[\s\S]*?(?:\*/|\z))|(?<literal>"# + strings
                + #")|(?<keyword>(?i:\b(?:select|from|where|join|on|as|group|by|order|limit|insert|into|update|delete|create|table|values|and|or|null)\b))|(?<number)"# + numbers + ")"
        default:
            let comment: String
            switch tag {
            case "py", "python", "sh", "bash", "zsh", "rb", "ruby", "yaml", "yml": comment = #"#[^\r\n]*"#
            case "css": comment = #"/\*[\s\S]*?(?:\*/|\z)"#
            case "json": comment = "(?!)"
            default: comment = #"//[^\r\n]*|/\*[\s\S]*?(?:\*/|\z)"#
            }
            pattern = "(?<comment>" + comment + ")|(?<literal>" + strings
                + ")|(?<keyword>" + words + ")|(?<number>" + numbers + ")"
        }
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return result }
        let palette = [("keyword", keyword), ("literal", literal), ("number", number), ("comment", markup)]
        regex.enumerateMatches(in: source, range: NSRange(location: 0, length: result.length)) { match, _, _ in
            guard let match else { return }
            for (name, color) in palette {
                let range = match.range(withName: name)
                if range.location != NSNotFound { result.addAttribute(.foregroundColor, value: color, range: range) }
            }
        }
        return result
    }
}

struct ProseInk {
    let attributed: NSAttributedString
    let hidden: [NSRange]

    func sourceOffset(forDisplayOffset offset: Int) -> Int {
        var raw = min(max(0, offset), attributed.length)
        for range in hidden where range.location <= raw { raw += range.length }
        return raw
    }

    private static let inline = try! NSRegularExpression(
        pattern: #"(?<code>(?<ticks>`+)(?!`)[^`\r\n].*?\k<ticks>(?!`))|(?<strong>\*\*[^*\r\n]+\*\*|__[^_\r\n]+__)|(?<strike>~~[^~\r\n]+~~)|(?<underline><u>[^\r\n]+?</u>)|(?<emphasis>\*[^*\r\n]+\*|(?<!\w)_[^_\r\n]+_(?!\w))"#
    )

    static func render(_ source: String, editing: Bool, settings: EditorSettings,
                       hideTrailingBreak: Bool = false) -> ProseInk {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        let result = NSMutableAttributedString(string: source, attributes: [
            .font: Ink.body(settings), .foregroundColor: Ink.text, .paragraphStyle: paragraph
        ])
        let full = NSRange(location: 0, length: result.length)
        let raw = source as NSString
        var hidden: [NSRange] = []

        func mark(_ range: NSRange) {
            if editing { result.addAttribute(.foregroundColor, value: Ink.markup, range: range) }
            else { hidden.append(range) }
        }

        raw.enumerateSubstrings(in: full, options: [.byLines, .substringNotRequired]) { _, line, enclosing, _ in
            let value = raw.substring(with: line)
            if let marker = value.range(of: #"^#{1,6}[ \t]+"#, options: .regularExpression) {
                let count = value.prefix(while: { $0 == "#" }).count
                let size = settings.textSize + (count == 1 ? 9 : count == 2 ? 5 : 2)
                let heading = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .systemFont(ofSize: size, weight: .semibold))
                result.addAttribute(.font, value: heading, range: line)
                mark(NSRange(location: line.location, length: value[marker].utf16.count))
            } else if let marker = value.range(of: NoteFormatting.linePrefix, options: .regularExpression) {
                let prefix = String(value[marker])
                let list = paragraph.mutableCopy() as! NSMutableParagraphStyle
                list.firstLineHeadIndent = 5
                list.headIndent = 25
                result.addAttribute(.paragraphStyle, value: list, range: enclosing)
                if prefix.hasPrefix(">") {
                    result.addAttribute(.foregroundColor, value: Ink.markup, range: line)
                }
                if !editing {
                    let replacement: String?
                    if prefix.hasPrefix(">") { replacement = "│ " }
                    else if prefix.contains("[ ]") { replacement = "☐ " }
                    else if prefix.lowercased().contains("[x]") { replacement = "☑ " }
                    else if prefix.first.map({ "-+*".contains($0) }) == true { replacement = "• " }
                    else { replacement = nil }
                    if let replacement {
                        let width = prefix.utf16.count
                        let visible = String(replacement.prefix(width))
                        result.replaceCharacters(in: NSRange(location: line.location, length: visible.utf16.count),
                                                 with: visible)
                        if width > visible.utf16.count {
                            hidden.append(NSRange(location: line.location + visible.utf16.count,
                                                  length: width - visible.utf16.count))
                        }
                    }
                }
            } else if value.range(of: #"^---[ \t]*$"#, options: .regularExpression) != nil && !editing {
                result.replaceCharacters(in: NSRange(location: line.location, length: 3), with: "───")
                result.addAttribute(.foregroundColor, value: Ink.markup, range: line)
            }
        }

        for match in inline.matches(in: source, range: full) {
            // Line markers and inline delimiters can overlap on incomplete Markdown.
            guard !hidden.contains(where: { NSIntersectionRange($0, match.range).length > 0 }) else { continue }
            let code = match.range(withName: "code").location != NSNotFound
            let strong = match.range(withName: "strong").location != NSNotFound
            let strike = match.range(withName: "strike").location != NSNotFound
            let underline = match.range(withName: "underline").location != NSNotFound
            let left = underline ? 3 : strong || strike ? 2 : code ? match.range(withName: "ticks").length : 1
            let right = underline ? 4 : left
            guard match.range.length > left + right else { continue }
            let inner = NSRange(location: match.range.location + left, length: match.range.length - left - right)
            let inherited = result.attribute(.font, at: inner.location, effectiveRange: nil) as? UIFont ?? Ink.body(settings)
            if code {
                result.addAttributes([.font: Ink.code(settings), .backgroundColor: Ink.codePaper], range: inner)
            } else if underline || strike {
                result.addAttribute(underline ? .underlineStyle : .strikethroughStyle,
                                    value: NSUnderlineStyle.single.rawValue, range: inner)
            } else {
                let trait: UIFontDescriptor.SymbolicTraits = strong ? .traitBold : .traitItalic
                if let descriptor = inherited.fontDescriptor.withSymbolicTraits(inherited.fontDescriptor.symbolicTraits.union(trait)) {
                    result.addAttribute(.font, value: UIFont(descriptor: descriptor, size: inherited.pointSize), range: inner)
                }
            }
            mark(NSRange(location: match.range.location, length: left))
            mark(NSRange(location: NSMaxRange(inner), length: right))
        }

        if !editing, hideTrailingBreak, let ending = source.last, ending.isNewline {
            let length = String(ending).utf16.count
            result.deleteCharacters(in: NSRange(location: result.length - length, length: length))
        }
        hidden.sort { $0.location < $1.location }
        for range in hidden.reversed() { result.deleteCharacters(in: range) }
        return ProseInk(attributed: result, hidden: hidden)
    }
}
