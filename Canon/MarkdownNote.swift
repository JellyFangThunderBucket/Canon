import Foundation

struct CodeFence: Codable, Equatable {
    var ticks: String
    var info: String
    var openingBreak: String
    var text: String = ""
    var closing: String?
    var closingBreak: String = ""

    var language: String {
        info.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
    }

    var markdown: String {
        ticks + info + openingBreak + text + closingBreak + (closing ?? "")
    }

    mutating func replaceText(_ newText: String) {
        text = newText
        if closing != nil && !newText.isEmpty && closingBreak.isEmpty {
            closingBreak = openingBreak.isEmpty ? "\n" : openingBreak
        }
        if openingBreak.isEmpty && !newText.isEmpty { openingBreak = "\n" }

        // Literal fence lines pasted into code need a longer outer fence.
        let longest = newText.split(whereSeparator: \.isNewline)
            .filter { MarkdownNote.isClosing(String($0)) }
            .map { $0.prefix(while: { $0 == "`" }).count }
            .max() ?? 0
        if longest >= ticks.count {
            let widened = String(repeating: "`", count: longest + 1)
            if let closing {
                self.closing = widened + closing.dropFirst(closing.prefix(while: { $0 == "`" }).count)
            }
            ticks = widened
        }
    }

    mutating func finish() {
        if openingBreak.isEmpty { openingBreak = "\n" }
        if closing == nil { closing = ticks + openingBreak }
        if let closing, closing.last?.isNewline != true { self.closing = closing + openingBreak }
        if !text.isEmpty && closingBreak.isEmpty { closingBreak = openingBreak }
    }
}

enum NoteContent: Codable, Equatable {
    case prose(String)
    case code(CodeFence)

    var markdown: String {
        switch self {
        case .prose(let text): return text
        case .code(let fence): return fence.markdown
        }
    }
}

struct NoteBlock: Identifiable, Codable, Equatable {
    var id = UUID()
    var content: NoteContent
}

struct MarkdownNote: Codable, Equatable {
    var blocks: [NoteBlock]
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.blocks == rhs.blocks && lhs.markdown.utf16.elementsEqual(rhs.markdown.utf16)
    }

    var markdown: String {
        var source = ""
        for block in blocks {
            let text = block.content.markdown
            guard !text.isEmpty else { continue }
            if !source.isEmpty && source.last?.isNewline != true { source += "\n" }
            source += text
        }
        return source
    }

    var isValid: Bool {
        !blocks.isEmpty && Set(blocks.map(\.id)).count == blocks.count &&
        MarkdownNote(markdown).markdown == markdown &&
        blocks.allSatisfy { block in
            guard case .code(let fence) = block.content else { return true }
            return MarkdownNote.parse(fence.markdown).first == .code(fence)
        }
    }

    var plainText: String {
        blocks.map { block in
            switch block.content {
            case .code(let fence): return fence.text + (fence.closingBreak.isEmpty ? "\n" : fence.closingBreak)
            case .prose(let text): return NoteFormatting.plain(text)
            }
        }.joined()
    }

    @discardableResult
    mutating func removeCode(_ id: UUID) -> UUID? {
        guard let index = blocks.firstIndex(where: { $0.id == id }),
              case .code = blocks[index].content else { return nil }
        blocks.remove(at: index)
        if index > 0, index < blocks.count,
           case .prose(let before) = blocks[index - 1].content, case .prose(let after) = blocks[index].content {
            let separator = !before.isEmpty && !after.isEmpty && before.last?.isNewline != true ? "\n" : ""
            blocks[index - 1].content = .prose(before + separator + after)
            blocks.remove(at: index)
            return blocks[index - 1].id
        }
        if blocks.isEmpty { blocks = [NoteBlock(content: .prose(""))] }
        return blocks[min(index, blocks.count - 1)].id
    }

    mutating func duplicateCode(_ id: UUID) -> UUID? {
        guard let index = blocks.firstIndex(where: { $0.id == id }),
              case .code(var fence) = blocks[index].content else { return nil }
        fence.finish()
        blocks[index].content = .code(fence)
        let copy = NoteBlock(content: .code(fence))
        blocks.insert(copy, at: index + 1)
        return copy.id
    }

    init(_ source: String) {
        blocks = Self.parse(source).map { NoteBlock(content: $0) }
        if blocks.isEmpty { blocks = [NoteBlock(content: .prose(""))] }
    }

    mutating func replaceMarkdown(_ source: String) {
        let parsed = Self.parse(source)
        var unused = Set(blocks.indices)
        var replacements: [NoteBlock?] = Array(repeating: nil, count: parsed.count)
        // Preserve exact blocks first, even when source edits shift their positions.
        for index in parsed.indices {
            if let match = unused.sorted().first(where: { blocks[$0].content == parsed[index] && blocks[$0].content.markdown.utf16.elementsEqual(parsed[index].markdown.utf16) }) {
                replacements[index] = blocks[match]
                unused.remove(match)
            }
        }
        for index in parsed.indices where replacements[index] == nil {
            let content = parsed[index]
            if unused.contains(index) {
                let original = blocks[index]
                switch (original.content, content) {
                case (.prose, .prose), (.code, .code):
                    replacements[index] = NoteBlock(id: original.id, content: content)
                    unused.remove(index)
                default: break
                }
            }
            if replacements[index] == nil { replacements[index] = NoteBlock(content: content) }
        }
        blocks = replacements.compactMap { $0 }
    }

    static func parse(_ source: String) -> [NoteContent] {
        var content: [NoteContent] = []
        var prose = ""
        var openFence: CodeFence?

        var lineStart = source.startIndex
        while lineStart < source.endIndex {
            let lineEnd = source[lineStart...].firstIndex(where: \.isNewline) ?? source.endIndex
            let nextLine = lineEnd == source.endIndex ? lineEnd : source.index(after: lineEnd)
            let line = String(source[lineStart..<lineEnd])
            let ending = String(source[lineEnd..<nextLine])
            lineStart = nextLine

            if var fence = openFence {
                if isClosing(line, minimum: fence.ticks.count) {
                    if fence.text.last?.isNewline == true {
                        fence.closingBreak = String(fence.text.removeLast())
                    }
                    fence.closing = line + ending
                    content.append(.code(fence))
                    openFence = nil
                } else {
                    fence.text += line + ending
                    openFence = fence
                }
            } else if let fence = opening(line, ending: ending) {
                if !prose.isEmpty { content.append(.prose(prose)) }
                prose = ""
                openFence = fence
            } else {
                prose += line + ending
            }
        }

        if let openFence {
            content.append(.code(openFence))
        } else {
            content.append(.prose(prose))
        }
        return content
    }

    static func opening(_ line: String, ending: String) -> CodeFence? {
        let ticks = line.prefix(while: { $0 == "`" })
        let info = line.dropFirst(ticks.count)
        guard ticks.count >= 3, !info.contains("`") else { return nil }
        return CodeFence(ticks: String(ticks), info: String(info), openingBreak: ending)
    }

    static func isClosing(_ line: String, minimum: Int = 3) -> Bool {
        let ticks = line.prefix(while: { $0 == "`" })
        return ticks.count >= minimum && line.dropFirst(ticks.count).allSatisfy { $0 == " " || $0 == "\t" }
    }

    /// UTF-16 ranges match UITextView, including selections around emoji.
    static func lines(around selection: NSRange, in text: String) -> (before: String, line: String, ending: String, after: String) {
        let source = text as NSString
        let range = source.lineRange(for: selection)
        let line = source.substring(with: range)
        let ending = line.last.flatMap { $0.isNewline ? String($0) : nil } ?? ""
        return (source.substring(to: range.location), String(line.dropLast(ending.count)), ending,
                source.substring(from: NSMaxRange(range)))
    }
}

extension MarkdownNote {
    struct Heading: Identifiable {
        let block: UUID
        let range: NSRange
        let title: String
        let level: Int
        var id: String { "\(block)-\(range.location)" }
    }

    var headings: [Heading] {
        blocks.flatMap { block -> [Heading] in
            guard case .prose(let source) = block.content else { return [] }
            return ProseMarkup(source).lines.compactMap { line in
                let level: Int
                switch line.format {
                case .title: level = 1
                case .heading: level = 2
                case .subheading: level = 3
                default: return nil
                }
                let title = line.body.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty else { return nil }
                let range = NSRange(location: line.raw.location + line.prefix.utf16.count, length: 0)
                return Heading(block: block.id, range: range, title: title, level: level)
            }
        }
    }

    func matches(_ query: String) -> [(block: UUID, range: NSRange, preview: String)] {
        guard !query.isEmpty else { return [] }
        var matches: [(UUID, NSRange, String)] = []
        for block in blocks {
            let text: NSString
            switch block.content {
            case .prose(let value): text = value as NSString
            case .code(let fence): text = fence.text as NSString
            }
            var offset = 0
            while offset < text.length, matches.count < 200 {
                let match = text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive],
                                       range: NSRange(location: offset, length: text.length - offset))
                guard match.location != NSNotFound, match.length > 0 else { break }
                let start = max(0, match.location - 45)
                let end = min(text.length, NSMaxRange(match) + 65)
                let context = text.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: end - start))
                let preview = text.substring(with: context).split(whereSeparator: \.isNewline).joined(separator: " ")
                matches.append((block.id, match, preview))
                offset = NSMaxRange(match)
            }
        }
        return matches
    }
}
