import UIKit

enum Ink {
    private static func color(_ light: UInt32, _ dark: UInt32) -> UIColor {
        UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((rgb >> 16) & 255) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        }
    }

    static let paper = color(0xFAF9F6, 0x1C1A19)
    static let surface = color(0xF0EEE8, 0x252122)
    static let codePaper = color(0xF0EEE8, 0x292426)
    static let border = color(0xE5E5E0, 0x483F40)
    static let text = color(0x252525, 0xF1EAE4)
    static let accent = color(0x802039, 0xF1A0B0)
    static let markup = color(0x777770, 0xBAABA7)
    static let destructive = color(0xA42C32, 0xF4A3A6)
    static let keyword = color(0x802039, 0xF3A1C0)
    static let literal = color(0x884121, 0xF4B28D)
    static let number = color(0x315789, 0xA2C7F1)

    static func body(_ settings: EditorSettings) -> UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(
            for: UIFont(name: "AvenirNext-Regular", size: settings.textSize) ?? .systemFont(ofSize: settings.textSize)
        )
    }

    static func code(_ settings: EditorSettings) -> UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(
            for: mono(size: settings.codeSize)
        )
    }

    static func mono(size: CGFloat) -> UIFont {
        UIFont(name: "Menlo-Regular", size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    static func menuFont(compatibleWith traits: UITraitCollection) -> UIFont {
        let base = UIFont(name: "GillSans", size: 17) ?? .systemFont(ofSize: 17)
        return UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: base, compatibleWith: traits)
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
        paragraph.lineBreakMode = settings.wrapCode ? .byCharWrapping : .byWordWrapping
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

enum ProseInk {
    static func inline(_ styles: Set<NoteFormatting>, settings: EditorSettings,
                       base: UIFont? = nil) -> [NSAttributedString.Key: Any] {
        let font = styles.contains(.inlineCode) ? Ink.code(settings) : (base ?? Ink.body(settings))
        var traits = font.fontDescriptor.symbolicTraits
        if styles.contains(.bold) { traits.insert(.traitBold) }
        if styles.contains(.italic) { traits.insert(.traitItalic) }
        let descriptor = font.fontDescriptor.withSymbolicTraits(traits)
        var attributes: [NSAttributedString.Key: Any] = [
            .font: descriptor.map { UIFont(descriptor: $0, size: font.pointSize) } ?? font,
            .foregroundColor: Ink.text
        ]
        if styles.contains(.underline) { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if styles.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        if styles.contains(.inlineCode) { attributes[.backgroundColor] = Ink.codePaper }
        return attributes
    }

    static func render(_ projection: ProseMarkup, settings: EditorSettings,
                       hideTrailingBreak: Bool = false) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        let result = NSMutableAttributedString(string: projection.text, attributes: [
            .font: Ink.body(settings), .foregroundColor: Ink.text, .paragraphStyle: paragraph
        ])

        for line in projection.lines where line.display.length > 0 {
            var base = Ink.body(settings)
            switch line.format {
            case .title, .heading, .subheading:
                let increase: Double = line.format == .title ? 9 : line.format == .heading ? 5 : 2
                let size = settings.textSize + increase
                let font = UIFont(name: "Baskerville-SemiBold", size: size) ?? .systemFont(ofSize: size, weight: .semibold)
                base = UIFontMetrics(forTextStyle: .title2).scaledFont(for: font)
                result.addAttribute(.font, value: base, range: line.display)
            case .blockquote, .bulletedList, .numberedList, .checklist:
                let list = paragraph.mutableCopy() as! NSMutableParagraphStyle
                list.firstLineHeadIndent = 3
                list.headIndent = 25
                result.addAttribute(.paragraphStyle, value: list, range: line.display)
            default: break
            }
            for run in line.runs {
                if run.decoration {
                    result.addAttribute(.foregroundColor, value: Ink.markup, range: run.display)
                } else {
                    result.addAttributes(inline(run.styles, settings: settings, base: base), range: run.display)
                }
            }
        }
        if hideTrailingBreak, let ending = projection.text.last, ending.isNewline {
            let length = String(ending).utf16.count
            result.deleteCharacters(in: NSRange(location: result.length - length, length: length))
        }
        return result
    }
}
