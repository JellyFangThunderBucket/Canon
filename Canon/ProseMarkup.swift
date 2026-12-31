import Foundation

/// The Markdown remains authoritative. This projection supplies visual runs and UTF-16 positions for UIKit.
struct ProseMarkup {
    struct Run {
        let text: String
        let raw: NSRange
        let display: NSRange
        let styles: Set<NoteFormatting>
        let decoration: Bool
    }

    struct Line {
        let raw: NSRange
        let display: NSRange
        let prefix: String
        let format: NoteFormatting?
        let ending: String
        let runs: [Run]

        var body: [Run] { runs.filter { !$0.decoration } }
        var start: Int { body.first?.display.location ?? NSMaxRange(display) - ending.utf16.count }
        var end: Int { NSMaxRange(display) - ending.utf16.count }
        var markdownEnd: Int { NSMaxRange(raw) - ending.utf16.count }
    }

    typealias Change = (text: String, selection: NSRange)
    let source: String
    let text: String
    let lines: [Line]

    init(_ source: String) {
        self.source = source
        let raw = source as NSString
        var result = ""
        var lines: [Line] = []
        var position = source.startIndex
        var rawOffset = 0
        repeat {
            let end = source[position...].firstIndex(where: \.isNewline) ?? source.endIndex
            let next = end == source.endIndex ? end : source.index(after: end)
            let line = String(source[position..<end])
            let ending = String(source[end..<next])
            let prefix = Self.prefix(in: line)
            let displayStart = result.utf16.count
            var runs: [Run] = []

            func append(_ range: NSRange, _ styles: Set<NoteFormatting>, _ decoration: String? = nil) {
                let value = decoration ?? raw.substring(with: range)
                guard !value.isEmpty else { return }
                runs.append(Run(text: value, raw: range,
                                display: NSRange(location: result.utf16.count, length: value.utf16.count),
                                styles: styles, decoration: decoration != nil))
                result += value
            }

            if !prefix.display.isEmpty {
                append(NSRange(location: rawOffset, length: prefix.raw.utf16.count), [], prefix.display)
            }
            let start = rawOffset + prefix.raw.utf16.count
            let finish = rawOffset + line.utf16.count
            if start < finish {
                Self.parseInline(raw, in: NSRange(location: start, length: finish - start), styles: []) {
                    append($0, $1)
                }
            }
            result += ending
            let length = line.utf16.count + ending.utf16.count
            lines.append(Line(raw: NSRange(location: rawOffset, length: length),
                              display: NSRange(location: displayStart, length: result.utf16.count - displayStart),
                              prefix: prefix.raw, format: prefix.format, ending: ending, runs: runs))
            rawOffset += length
            position = next
            if next == source.endIndex && !ending.isEmpty {
                lines.append(Line(raw: NSRange(location: rawOffset, length: 0),
                                  display: NSRange(location: result.utf16.count, length: 0),
                                  prefix: "", format: nil, ending: "", runs: []))
            }
        } while position < source.endIndex
        self.lines = lines
        self.text = result
    }

    func lineIndex(at offset: Int) -> Int {
        lines.lastIndex { $0.display.location <= offset } ?? 0
    }

    func sourceOffset(_ offset: Int, upstream: Bool = false) -> Int {
        let offset = min(max(0, offset), text.utf16.count)
        let line = lines[lineIndex(at: offset)]
        if offset >= line.end {
            if upstream, offset == line.end, let last = line.body.last { return NSMaxRange(last.raw) }
            return line.markdownEnd + offset - line.end
        }
        if upstream, let run = line.body.last(where: { NSMaxRange($0.display) == offset }) {
            return NSMaxRange(run.raw)
        }
        if let run = line.runs.first(where: { NSLocationInRange(offset, $0.display) }) {
            if run.decoration { return NSMaxRange(run.raw) }
            return run.raw.location + offset - run.display.location
        }
        return line.raw.location + line.prefix.utf16.count
    }

    func sourceRange(_ range: NSRange) -> NSRange {
        let start = sourceOffset(range.location)
        let end = range.length == 0 ? start : sourceOffset(NSMaxRange(range), upstream: true)
        return NSRange(location: start, length: max(0, end - start))
    }

    func displayOffset(_ offset: Int) -> Int {
        let offset = min(max(0, offset), source.utf16.count)
        let line = lines.last(where: { $0.raw.location <= offset }) ?? lines[0]
        if offset >= line.markdownEnd { return line.end + offset - line.markdownEnd }
        for run in line.body {
            if offset <= run.raw.location { return run.display.location }
            if offset <= NSMaxRange(run.raw) { return run.display.location + offset - run.raw.location }
        }
        return line.end
    }

    func displayRange(_ raw: NSRange) -> NSRange {
        let start = displayOffset(raw.location)
        return NSRange(location: start, length: max(0, displayOffset(NSMaxRange(raw)) - start))
    }

    func styles(at offset: Int) -> Set<NoteFormatting> {
        lines[lineIndex(at: offset)].body.first { NSLocationInRange(offset, $0.display) }?.styles ?? []
    }

    func formatted(_ format: NoteFormatting, range: NSRange) -> Change {
        let raw = source as NSString
        if !format.isInline {
            let mapped = sourceRange(range)
            let first = lineIndex(at: range.location)
            if format == .divider, lines[first].format != .divider {
                let insertion = mapped.location
                let prefix = insertion == 0 || raw.substring(to: insertion).last?.isNewline == true ? "" : "\n"
                let marker = prefix + "---\n"
                let value = raw.replacingCharacters(in: NSRange(location: insertion, length: 0), with: marker)
                let caret = ProseMarkup(value).displayOffset(insertion + marker.utf16.count)
                return (value, NSRange(location: caret, length: range.length))
            }
            let last = lineIndex(at: range.length == 0 ? range.location : NSMaxRange(range) - 1)
            let affected = lines[first...last]
            let removing = affected.allSatisfy { $0.format == format }
            let replacement = affected.enumerated().map { index, line -> String in
                if line.format == .divider, format == .divider { return "" }
                let start = line.raw.location + line.prefix.utf16.count
                let body = raw.substring(with: NSRange(location: start, length: line.markdownEnd - start))
                return (removing ? "" : format.marker(number: index + 1)) + body + line.ending
            }.joined()
            let target = NSRange(location: lines[first].raw.location, length: NSMaxRange(lines[last].raw) - lines[first].raw.location)
            let value = raw.replacingCharacters(in: target, with: replacement)
            let updated = ProseMarkup(value)
            func moved(_ offset: Int) -> Int {
                let index = lineIndex(at: offset)
                guard index <= last else {
                    return offset + updated.text.utf16.count - text.utf16.count
                }
                if format == .divider { return min(lines[first].display.location, updated.text.utf16.count) }
                let line = updated.lines[min(index, updated.lines.count - 1)]
                return min(line.end, line.start + max(0, offset - lines[index].start))
            }
            let start = moved(range.location)
            let end = range.length == 0 ? start : moved(NSMaxRange(range))
            return (value, NSRange(location: start, length: max(0, end - start)))
        }

        guard range.length > 0 else { return (source, range) }
        let targets = lines.flatMap(\.body).filter { NSIntersectionRange($0.display, range).length > 0 }
        guard !targets.isEmpty else { return (source, range) }
        let removing = targets.allSatisfy { $0.styles.contains(format) }
        var value = source
        for line in lines.reversed() {
            guard line.body.contains(where: { NSIntersectionRange($0.display, range).length > 0 }) else { continue }
            let spans = Self.partition(line.body, at: [range.location, NSMaxRange(range)])
            let styled = spans.map { span -> Fragment in
                guard NSLocationInRange(span.display.location, range) else { return Fragment(span.text, span.styles) }
                var styles = span.styles
                if removing { styles.remove(format) } else { styles.insert(format) }
                return Fragment(span.text, styles)
            }
            // The code span is itself literal. Outer styles can coexist without interpreting its body.
            let target = NSRange(location: line.raw.location + line.prefix.utf16.count,
                                 length: line.markdownEnd - line.raw.location - line.prefix.utf16.count)
            value = (value as NSString).replacingCharacters(in: target, with: Self.serialize(styled))
        }
        return (value, range)
    }

    /// Edits inside a run use its exact source positions. Crossing runs rebuilds only the affected lines.
    func replacing(_ range: NSRange, with replacement: String,
                   typingStyles: Set<NoteFormatting>? = nil, literal: Bool = false) -> Change {
        let raw = source as NSString
        let first = lineIndex(at: range.location)
        let last = lineIndex(at: NSMaxRange(range))
        let line = lines[first]
        let mapped = sourceRange(range)
        let leftRun = line.body.last { NSMaxRange($0.display) == range.location }
        let naturalStyles = styles(at: range.location)
        let desired = typingStyles ?? naturalStyles
        let plain = !replacement.contains(where: \.isNewline)
        let oneRun = line.body.contains {
            $0.display.location <= range.location && NSMaxRange(range) <= NSMaxRange($0.display) &&
                $0.raw.location <= mapped.location && NSMaxRange(mapped) <= NSMaxRange($0.raw)
        }
        let includesDecoration = range.length > 0 && range.location < line.start
        let hasStyling = lines[first...last].contains { $0.body.contains { !$0.styles.isEmpty } }
        if first == last && !includesDecoration && ((oneRun && plain && desired == naturalStyles &&
            !(replacement.isEmpty && range.length > 0 && line.body.contains(where: { $0.display == range && !$0.styles.isEmpty }))) ||
            (!hasStyling && desired.isEmpty)) {
            let insertion = literal && desired.isEmpty ? Self.escaped(replacement) : replacement
            let value = raw.replacingCharacters(in: mapped, with: insertion)
            let caret = ProseMarkup(value).displayOffset(mapped.location + insertion.utf16.count)
            return (value, NSRange(location: caret, length: 0))
        }
        if range.length == 0, plain, !desired.isEmpty, let leftRun, leftRun.styles == desired,
           !replacement.contains("`") {
            let insertion = literal && !desired.contains(.inlineCode) ? Self.escaped(replacement) : replacement
            let offset = NSMaxRange(leftRun.raw)
            let value = raw.replacingCharacters(in: NSRange(location: offset, length: 0), with: insertion)
            let caret = ProseMarkup(value).displayOffset(offset + insertion.utf16.count)
            return (value, NSRange(location: caret, length: 0))
        }

        let tail = lines[last]
        let before = Self.partition(line.body, at: [range.location])
            .filter { NSMaxRange($0.display) <= range.location }.map { Fragment($0.text, $0.styles) }
        let after = Self.partition(tail.body, at: [NSMaxRange(range)])
            .filter { $0.display.location >= NSMaxRange(range) }.map { Fragment($0.text, $0.styles) }
        let joinsAtParagraphStart = first != last && range.location <= line.start &&
            NSMaxRange(range) == tail.display.location && replacement.isEmpty
        let prefix = joinsAtParagraphStart ? tail.prefix :
            (includesDecoration && line.display.location == range.location ? "" : line.prefix)
        let input = literal && desired.isEmpty ? Self.escaped(replacement) : replacement
        let inserted = Fragment(input, desired)
        let left = prefix + Self.serialize(before + [inserted])
        let rebuilt = prefix + Self.serialize(before + [inserted] + after) + tail.ending
        let target = NSRange(location: line.raw.location, length: NSMaxRange(tail.raw) - line.raw.location)
        let value = raw.replacingCharacters(in: target, with: rebuilt)
        let caret = line.display.location + ProseMarkup(left).text.utf16.count
        return (value, NSRange(location: min(caret, ProseMarkup(value).text.utf16.count), length: 0))
    }

    static func difference(from old: String, to updated: String) -> (range: NSRange, text: String)? {
        guard !old.utf16.elementsEqual(updated.utf16) else { return nil }
        let a = Array(old), b = Array(updated)
        var start = 0, end = 0
        while start < min(a.count, b.count), String(a[start]).utf16.elementsEqual(String(b[start]).utf16) { start += 1 }
        while end < min(a.count, b.count) - start, String(a[a.count - 1 - end]).utf16.elementsEqual(String(b[b.count - 1 - end]).utf16) { end += 1 }
        return (NSRange(location: String(a.prefix(start)).utf16.count,
                        length: String(a[start..<(a.count - end)]).utf16.count),
                String(b[start..<(b.count - end)]))
    }

    private static let linePattern = try! NSRegularExpression(pattern: NoteFormatting.linePrefix)
    private static func prefix(in line: String) -> (raw: String, display: String, format: NoteFormatting?) {
        if line.range(of: #"^(?:---+|\*\*\*+|___+)[ \t]*$"#, options: .regularExpression) != nil {
            return (line, "────────────", .divider)
        }
        let length = line.utf16.count
        guard let match = linePattern.firstMatch(in: line, range: NSRange(location: 0, length: length)) else {
            return ("", "", nil)
        }
        let prefix = (line as NSString).substring(with: match.range)
        if prefix.hasPrefix("#") {
            let depth = prefix.prefix(while: { $0 == "#" }).count
            return (prefix, "", depth == 1 ? .title : depth == 2 ? .heading : .subheading)
        }
        if prefix.hasPrefix(">") { return (prefix, "│ ", .blockquote) }
        if prefix.contains("[ ]") { return (prefix, "☐ ", .checklist) }
        if prefix.lowercased().contains("[x]") { return (prefix, "☑ ", .checklist) }
        if prefix.first?.isNumber == true {
            return (prefix, String(prefix.prefix(while: \.isNumber)) + ". ", .numberedList)
        }
        return (prefix, "• ", .bulletedList)
    }

    private static let tokens = try! NSRegularExpression(
        pattern: #"`+|\*+|_+|~~|</?(?:u|em|strong|s)>|\\[\\`*_~<>\[\]#-]"#,
        options: .caseInsensitive
    )

    private static func parseInline(_ source: NSString, in range: NSRange, styles: Set<NoteFormatting>,
                                    emit: (NSRange, Set<NoteFormatting>) -> Void) {
        let matches = tokens.matches(in: source as String, range: range).map(\.range)
        var cursor = range.location
        var i = 0
        while i < matches.count {
            let token = matches[i]
            let marker = source.substring(with: token).lowercased()
            if marker.hasPrefix("\\") {
                if token.location > cursor { emit(NSRange(location: cursor, length: token.location - cursor), styles) }
                emit(NSRange(location: token.location + 1, length: 1), styles)
                cursor = NSMaxRange(token)
                i += 1
                continue
            }
            guard let (closing, extra) = delimiters(marker), !marker.hasPrefix("</"),
                  let end = closingIndex(closing, after: i, in: matches, source: source,
                                         literal: extra.contains(.inlineCode)) else { i += 1; continue }
            let close = matches[end]
            var inside = NSRange(location: NSMaxRange(token), length: close.location - NSMaxRange(token))
            let content = source.substring(with: inside)
            if marker.hasPrefix("_") {
                let word = CharacterSet.alphanumerics
                func isWord(_ position: Int) -> Bool {
                    guard position >= range.location, position < NSMaxRange(range),
                          let scalar = UnicodeScalar(source.character(at: position)) else { return false }
                    return word.contains(scalar)
                }
                if isWord(token.location - 1) || isWord(NSMaxRange(close)) { i += 1; continue }
            }
            if !marker.hasPrefix("<"), marker.first != "`",
               (content.first?.isWhitespace == true || content.last?.isWhitespace == true) {
                i += 1
                continue
            }
            if token.location > cursor { emit(NSRange(location: cursor, length: token.location - cursor), styles) }
            if extra.contains(.inlineCode) {
                if content.first == " ", content.last == " ", content.contains(where: { !$0.isWhitespace }) {
                    inside = NSRange(location: inside.location + 1, length: inside.length - 2)
                }
                emit(inside, styles.union(extra))
            } else {
                parseInline(source, in: inside, styles: styles.union(extra), emit: emit)
            }
            cursor = NSMaxRange(close)
            i = end + 1
        }
        if cursor < NSMaxRange(range) { emit(NSRange(location: cursor, length: NSMaxRange(range) - cursor), styles) }
    }

    private static func closingIndex(_ marker: String, after index: Int, in matches: [NSRange],
                                     source: NSString, literal: Bool) -> Int? {
        var next = index + 1
        while next < matches.count {
            let token = source.substring(with: matches[next]).lowercased()
            if token == marker, matches[next].location > NSMaxRange(matches[index]) { return next }
            if !literal, token.first == "`",
               let end = matches[(next + 1)...].firstIndex(where: {
                   $0.location > NSMaxRange(matches[next]) && source.substring(with: $0) == token
               }) {
                next = end + 1
            } else {
                next += 1
            }
        }
        return nil
    }

    private static func delimiters(_ marker: String) -> (String, Set<NoteFormatting>)? {
        switch marker {
        case "*", "_": return (marker, [.italic])
        case "**", "__": return (marker, [.bold])
        case "***", "___": return (marker, [.bold, .italic])
        case "~~": return (marker, [.strikethrough])
        case "<u>": return ("</u>", [.underline])
        case "<em>": return ("</em>", [.italic])
        case "<strong>": return ("</strong>", [.bold])
        case "<s>": return ("</s>", [.strikethrough])
        default: return marker.first == "`" ? (marker, [.inlineCode]) : nil
        }
    }

    private struct Fragment {
        var text: String
        var styles: Set<NoteFormatting>
        init(_ text: String, _ styles: Set<NoteFormatting>) { self.text = text; self.styles = styles }
    }

    private static func partition(_ runs: [Run], at offsets: [Int]) -> [Run] {
        runs.flatMap { run in
            var start = run.display.location
            return (offsets.filter { start < $0 && $0 < NSMaxRange(run.display) }.sorted() + [NSMaxRange(run.display)]).map { end in
                let local = start - run.display.location
                let range = NSRange(location: local, length: end - start)
                let piece = Run(text: (run.text as NSString).substring(with: range),
                                raw: NSRange(location: run.raw.location + local, length: range.length),
                                display: NSRange(location: start, length: range.length), styles: run.styles, decoration: false)
                start = end
                return piece
            }
        }
    }

    static func markdownForPaste(_ runs: [(String, Set<NoteFormatting>)]) -> String {
        var source = ""
        var line: [Fragment] = []
        for (value, styles) in runs {
            var start = value.startIndex
            for index in value.indices where value[index].isNewline {
                let text = String(value[start..<index])
                line.append(Fragment(styles.contains(.inlineCode) ? text : escaped(text), styles))
                source += serialize(line) + String(value[index])
                line.removeAll(keepingCapacity: true)
                start = value.index(after: index)
            }
            let rest = String(value[start...])
            line.append(Fragment(styles.contains(.inlineCode) ? rest : escaped(rest), styles))
        }
        return source + serialize(line)
    }

    private static func serialize(_ fragments: [Fragment]) -> String {
        var runs: [Fragment] = []
        for fragment in fragments where !fragment.text.isEmpty {
            if runs.last?.styles == fragment.styles { runs[runs.count - 1].text += fragment.text }
            else { runs.append(fragment) }
        }
        // Keep compatible styles open across adjacent runs. Use unambiguous inline HTML when styles overlap.
        let order: [NoteFormatting] = [.bold, .italic, .underline, .strikethrough]
        let combined = runs.contains {
            ($0.styles.contains(.bold) && $0.styles.contains(.italic)) ||
                (!$0.styles.isEmpty && ($0.text.first?.isWhitespace == true || $0.text.last?.isWhitespace == true))
        }
        func tags(_ style: NoteFormatting) -> (String, String) {
            switch style {
            case .bold: return combined ? ("<strong>", "</strong>") : ("**", "**")
            case .italic: return combined ? ("<em>", "</em>") : ("*", "*")
            case .underline: return ("<u>", "</u>")
            default: return combined ? ("<s>", "</s>") : ("~~", "~~")
            }
        }
        var output = ""
        var active: [NoteFormatting] = []
        for run in runs {
            let next = order.filter(run.styles.contains)
            let shared = zip(active, next).prefix(while: { $0.0 == $0.1 }).count
            output += active.dropFirst(shared).reversed().map { tags($0).1 }.joined()
            output += next.dropFirst(shared).map { tags($0).0 }.joined()
            if run.styles.contains(.inlineCode) {
                let longest = run.text.split(whereSeparator: { $0 != "`" }).map(\.count).max() ?? 0
                let marker = String(repeating: "`", count: longest + 1)
                let pad = run.text.first == "`" || run.text.last == "`" ||
                    (run.text.first == " " && run.text.last == " " && run.text.contains(where: { !$0.isWhitespace })) ? " " : ""
                output += marker + pad + run.text + pad + marker
            } else {
                output += run.text
            }
            active = next
        }
        return output + active.reversed().map { tags($0).1 }.joined()
    }

    private static func escaped(_ value: String) -> String {
        value.replacingOccurrences(of: #"([\\`*_~<>\[\]#-])"#, with: #"\\$1"#, options: .regularExpression)
    }
}
