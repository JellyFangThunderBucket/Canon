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

    func apply(to source: String, selection: NSRange) -> (text: String, selection: NSRange) {
        let raw = source as NSString
        let start = min(selection.location, raw.length)
        let range = NSRange(location: start, length: min(selection.length, raw.length - start))
        let selected = raw.substring(with: range)
        let markers: (String, String)?
        switch self {
        case .bold: markers = ("**", "**")
        case .italic: markers = ("*", "*")
        case .underline: markers = ("<u>", "</u>")
        case .strikethrough: markers = ("~~", "~~")
        case .inlineCode:
            let longest = selected.split(omittingEmptySubsequences: false, whereSeparator: { $0 != "`" })
                .map(\.count).max() ?? 0
            let ticks = String(repeating: "`", count: longest + 1)
            if selected.first == "`" || selected.last == "`" {
                markers = (ticks + " ", " " + ticks)
            } else {
                markers = (ticks, ticks)
            }
        default: markers = nil
        }

        if let (left, right) = markers {
            let leftCount = left.utf16.count
            let rightCount = right.utf16.count
            if start >= leftCount, NSMaxRange(range) + rightCount <= raw.length {
                let enclosing = NSRange(location: start - leftCount, length: leftCount + range.length + rightCount)
                if raw.substring(with: enclosing) == left + selected + right {
                    return (raw.replacingCharacters(in: enclosing, with: selected),
                            NSRange(location: enclosing.location, length: range.length))
                }
            }
            return (raw.replacingCharacters(in: range, with: left + selected + right),
                    NSRange(location: start + leftCount, length: range.length))
        }

        if self == .divider {
            let prefix = start == 0 || raw.substring(to: start).last?.isNewline == true ? "" : "\n"
            let insertion = prefix + "---\n"
            return (raw.replacingCharacters(in: NSRange(location: start, length: 0), with: insertion),
                    NSRange(location: start + insertion.utf16.count, length: range.length))
        }

        let paragraph = raw.lineRange(for: range)
        let original = raw.substring(with: paragraph)
        var lines: [String] = []
        var lineStart = original.startIndex
        var firstDelta = 0
        repeat {
            let end = original[lineStart...].firstIndex(where: \.isNewline) ?? original.endIndex
            let next = end == original.endIndex ? end : original.index(after: end)
            let line = String(original[lineStart..<end])
            let prefix: String
            switch self {
            case .title: prefix = "# "
            case .heading: prefix = "## "
            case .subheading: prefix = "### "
            case .blockquote: prefix = "> "
            case .bulletedList: prefix = "- "
            case .numberedList: prefix = "\(lines.count + 1). "
            case .checklist: prefix = "- [ ] "
            default: prefix = ""
            }
            let existing = line.range(of: Self.linePrefix, options: .regularExpression)
            let previous = existing.map { String(line[$0]) } ?? ""
            let content = line.dropFirst(previous.count)
            let marker = previous == prefix ? "" : prefix
            if lines.isEmpty { firstDelta = marker.utf16.count - previous.utf16.count }
            lines.append(marker + content + original[end..<next])
            lineStart = next
        } while lineStart < original.endIndex

        let replacement = lines.joined()
        let newStart = max(paragraph.location, range.location + firstDelta)
        let result = raw.replacingCharacters(in: paragraph, with: replacement)
        let limit = min(result.utf16.count, paragraph.location + replacement.utf16.count)
        let length = range.length == 0 ? 0 : max(0, limit - newStart)
        return (result, NSRange(location: min(newStart, limit), length: length))
    }

    static let linePrefix = #"^(?:#{1,6}[ \t]+|>[ \t]*|[-+*][ \t]+\[[ xX]\][ \t]+|[-+*][ \t]+|\d+[.)][ \t]+)"#

    static func plain(_ source: String) -> String {
        let substitutions = [
            (#"(?m)^#{1,6}[ \t]+"#, ""),
            (#"(?m)^>[ \t]?"#, ""),
            (#"(?m)^[-+*][ \t]+(?!\[[ xX]\])"#, "• "),
            (#"(?m)^[-+*][ \t]+\[ \][ \t]+"#, "☐ "),
            (#"(?m)^[-+*][ \t]+\[[xX]\][ \t]+"#, "☑ "),
            (#"(?m)^---[ \t]*$"#, "────────"),
            (#"<u>(.*?)</u>"#, "$1"),
            (#"\*\*(.*?)\*\*|__(.*?)__"#, "$1$2"),
            (#"~~(.*?)~~"#, "$1"),
            (#"(?<!\*)\*([^*\r\n]+)\*(?!\*)|(?<!\w)_([^_\r\n]+)_(?!\w)"#, "$1$2"),
            (#"(`+)([^`\r\n]+.*?)\1"#, "$2")
        ]
        return substitutions.reduce(source) { text, pair in
            text.replacingOccurrences(of: pair.0, with: pair.1, options: .regularExpression)
        }
    }
}
