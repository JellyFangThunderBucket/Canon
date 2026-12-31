import UIKit

enum Ink {
    static let paper = UIColor(red: 0.985, green: 0.977, blue: 0.947, alpha: 1)
    static let codePaper = UIColor(red: 0.947, green: 0.949, blue: 0.917, alpha: 1)
    static let border = UIColor(red: 0.862, green: 0.877, blue: 0.826, alpha: 1)
    static let text = UIColor(red: 0.119, green: 0.145, blue: 0.112, alpha: 1)
    static let green = UIColor(red: 0.260, green: 0.369, blue: 0.261, alpha: 1)
    static let markup = UIColor(red: 0.365, green: 0.425, blue: 0.342, alpha: 1)
    static let keyword = UIColor(red: 0.51, green: 0.15, blue: 0.43, alpha: 1)
    static let literal = UIColor(red: 0.62, green: 0.22, blue: 0.15, alpha: 1)
    static let number = UIColor(red: 0.16, green: 0.32, blue: 0.61, alpha: 1)
    static var body: UIFont { .preferredFont(forTextStyle: .body) }
    static var code: UIFont {
        UIFontMetrics(forTextStyle: .body).scaledFont(for: .monospacedSystemFont(ofSize: 15, weight: .regular))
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

    static func codeAttributes(_ source: String, language: String) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        paragraph.defaultTabInterval = ceil(code.pointSize * 0.603 * 4)
        paragraph.tabStops = []
        let result = NSMutableAttributedString(string: source, attributes: [
            .font: code, .foregroundColor: text, .paragraphStyle: paragraph
        ])
        let tag = language.lowercased()
        guard !tag.isEmpty, !["txt", "text", "plaintext"].contains(tag) else { return result }

        let pattern: String
        switch tag {
        case "html", "xml":
            pattern = #"(?<comment><!--[\s\S]*?(?:-->|\z))|(?<literal)"# + strings
                + #")|(?<keyword></?[\w:-]+|/?>)|(?<number>[\w:-]+(?=\s*=))"#
        case "regex", "regexp":
            pattern = #"(?<literal>\[(?:\\.|[^\]\\])*\])|(?<keyword>\\.|[?*+|^$().{}])"#
        case "sql":
            pattern = #"(?<comment>--[^\r\n]*|/\*[\s\S]*?(?:\*/|\z))|(?<literal)"# + strings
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
        var raw = offset
        for range in hidden where range.location <= raw { raw += range.length }
        return raw
    }

    static func render(_ source: String, editing: Bool) -> ProseInk {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 5
        let result = NSMutableAttributedString(string: source, attributes: [
            .font: Ink.body, .foregroundColor: Ink.text, .paragraphStyle: paragraph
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
                let markerLength = value[marker].utf16.count
                let heading = UIFontMetrics(forTextStyle: .title2).scaledFont(
                    for: .systemFont(ofSize: value.hasPrefix("##") ? 21 : 25, weight: .bold)
                )
                result.addAttribute(.font, value: heading, range: line)
                mark(NSRange(location: line.location, length: markerLength))
            } else if value.range(of: #"^[-+*][ \t]+"#, options: .regularExpression) != nil ||
                        value.range(of: #"^\d+[.)][ \t]+"#, options: .regularExpression) != nil {
                let list = paragraph.mutableCopy() as! NSMutableParagraphStyle
                list.firstLineHeadIndent = 6
                list.headIndent = 24
                result.addAttribute(.paragraphStyle, value: list, range: enclosing)
            }
        }

        let inline = try! NSRegularExpression(
            pattern: #"(?<code>`([^`\r\n]+)`)|(?<strong>\*\*([^*\r\n]+)\*\*|__([^_\r\n]+)__)|(?<emphasis>\*([^*\r\n]+)\*|(?<!\w)_([^_\r\n]+)_(?!\w))"#
        )
        for match in inline.matches(in: source, range: full) {
            let code = match.range(withName: "code").location != NSNotFound
            let strong = match.range(withName: "strong").location != NSNotFound
            let delimiter = strong ? 2 : 1
            let inner = NSRange(location: match.range.location + delimiter, length: match.range.length - 2 * delimiter)
            let inherited = result.attribute(.font, at: inner.location, effectiveRange: nil) as? UIFont ?? Ink.body
            if code {
                result.addAttributes([.font: Ink.code, .backgroundColor: Ink.codePaper], range: inner)
            } else {
                let trait: UIFontDescriptor.SymbolicTraits = strong ? .traitBold : .traitItalic
                if let descriptor = inherited.fontDescriptor.withSymbolicTraits(inherited.fontDescriptor.symbolicTraits.union(trait)) {
                    result.addAttribute(.font, value: UIFont(descriptor: descriptor, size: inherited.pointSize), range: inner)
                }
            }
            mark(NSRange(location: match.range.location, length: delimiter))
            mark(NSRange(location: NSMaxRange(inner), length: delimiter))
        }

        if !editing {
            let bullets = try! NSRegularExpression(pattern: #"(?m)^[-+*](?=[ \t]+)"#)
            for match in bullets.matches(in: source, range: full) {
                result.replaceCharacters(in: match.range, with: "•")
            }
        }
        hidden.sort { $0.location < $1.location }
        for range in hidden.reversed() { result.deleteCharacters(in: range) }
        return ProseInk(attributed: result, hidden: hidden)
    }
}
