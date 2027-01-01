import Foundation

enum NotebookAppearance: String, Codable, CaseIterable {
    case light, dark, system
}

struct EditorSettings: Codable, Equatable {
    var appearance: NotebookAppearance = .system
    var textSize = 17.0
    var codeSize = 15.0
    var capitalization = true
    var correction = true
    var spelling = true
    var toolbar = true
    var wrapCode = false

    var isValid: Bool {
        (14...26).contains(textSize) && (12...24).contains(codeSize)
    }
}

struct SavedNote: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var document: MarkdownNote
    var folderID: UUID?
    var pinned = false
    var created = Date()
    var modified = Date()
    var opened = Date()
    var trashed: Date?

    var preview: String {
        String(document.plainText.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(160))
    }
}

struct NoteFolder: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
}

enum NoteFilter: Hashable {
    case all, recent, pinned, folder(UUID), trash, search
}

enum NotebookDataError: LocalizedError {
    case invalidBackup
    case tooLarge

    var errorDescription: String? {
        switch self {
        case .invalidBackup: return "This file is not a supported Kanōn backup."
        case .tooLarge: return "This backup exceeds the 100 MB import limit."
        }
    }
}

struct NotebookData: Codable, Equatable {
    var format = "Kanon.Notebook"
    var version = 1
    var notes: [SavedNote] = []
    var folders: [NoteFolder] = []
    var currentID: UUID?
    var settings = EditorSettings()

    var current: SavedNote? { notes.first { $0.id == currentID && $0.trashed == nil } }

    static func load(from directory: URL) throws -> Self {
        let notebook = directory.appendingPathComponent("Notebook.json")
        do {
            return try decode(Data(contentsOf: notebook))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            let legacy = directory.appendingPathComponent("Note.md")
            let source: String
            do {
                source = try String(contentsOf: legacy, encoding: .utf8)
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                source = ""
            }
            var data = Self()
            data.newNote(source: source)
            try data.save(to: directory)
            return data
        }
    }

    func save(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try encoded().write(to: directory.appendingPathComponent("Notebook.json"), options: .atomic)
    }

    func encoded() throws -> Data {
        try JSONEncoder().encode(self)
    }

    static func decode(_ bytes: Data) throws -> Self {
        let backup: Self
        do { backup = try JSONDecoder().decode(Self.self, from: bytes) }
        catch { throw NotebookDataError.invalidBackup }
        let folderIDs = Set(backup.folders.map(\.id))
        guard backup.format == "Kanon.Notebook", backup.version == 1, backup.settings.isValid,
              folderIDs.count == backup.folders.count,
              Set(backup.notes.map(\.id)).count == backup.notes.count,
              backup.currentID == nil || backup.current != nil,
              backup.folders.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              backup.notes.allSatisfy({ note in
                  !note.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                  (note.folderID.map(folderIDs.contains) ?? true) &&
                  note.document.isValid
              }) else { throw NotebookDataError.invalidBackup }
        return backup
    }

    static func importBackup(from file: URL) throws -> Self {
        let accessed = file.startAccessingIfAvailable()
        defer { if accessed { file.stopAccessingIfAvailable() } }
        let limit = 100 * 1024 * 1024
        if let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > limit {
            throw NotebookDataError.tooLarge
        }
        let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
        guard bytes.count <= limit else { throw NotebookDataError.tooLarge }
        return try decode(bytes)
    }

    @discardableResult
    mutating func newNote(source: String = "", folderID: UUID? = nil) -> UUID {
        let note = SavedNote(title: "Untitled", document: MarkdownNote(source), folderID: folderID)
        notes.append(note)
        currentID = note.id
        return note.id
    }

    mutating func open(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id && $0.trashed == nil }) else { return }
        notes[index].opened = Date()
        currentID = id
    }

    mutating func trash(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id && $0.trashed == nil }) else { return }
        notes[index].trashed = Date()
        if currentID == id { currentID = matching(.recent).first?.id }
    }

    mutating func permanentlyDelete(_ id: UUID) {
        notes.removeAll { $0.id == id && $0.trashed != nil }
    }

    mutating func emptyTrash() {
        notes.removeAll { $0.trashed != nil }
    }

    mutating func restore(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].trashed = nil
        open(id)
    }

    mutating func duplicate(_ id: UUID) {
        guard let source = notes.first(where: { $0.id == id && $0.trashed == nil }) else { return }
        let copy = SavedNote(title: source.title + " copy", document: MarkdownNote(source.document.markdown),
                             folderID: source.folderID)
        notes.append(copy)
        currentID = copy.id
    }

    func matching(_ filter: NoteFilter, query: String = "") -> [SavedNote] {
        let visible = notes.filter { note in
            if filter == .trash { return note.trashed != nil }
            guard note.trashed == nil else { return false }
            switch filter {
            case .pinned: return note.pinned
            case .folder(let id): return note.folderID == id
            case .search:
                let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
                return term.isEmpty || note.title.localizedStandardContains(term) ||
                    note.document.markdown.localizedStandardContains(term)
            default: return true
            }
        }
        switch filter {
        case .recent: return visible.sorted { $0.opened > $1.opened }
        case .trash: return visible.sorted { ($0.trashed ?? .distantPast) > ($1.trashed ?? .distantPast) }
        default: return visible.sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned }
            return lhs.modified > rhs.modified
        }
        }
    }

    /// Restoring adds older or conflicting copies without replacing the current notebook.
    mutating func merge(_ backup: Self) {
        let existingFolders = Dictionary(uniqueKeysWithValues: folders.map { ($0.id, $0) })
        var mappedFolders: [UUID: UUID] = [:]
        for var folder in backup.folders {
            let original = folder.id
            if let existing = existingFolders[original], existing != folder { folder.id = UUID() }
            mappedFolders[original] = folder.id
            if !folders.contains(where: { $0.id == folder.id }) { folders.append(folder) }
        }
        let existingNotes = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
        for var note in backup.notes {
            note.folderID = note.folderID.flatMap { mappedFolders[$0] }
            if let existing = existingNotes[note.id] {
                if existing.title == note.title && existing.document == note.document && existing.folderID == note.folderID &&
                    existing.pinned == note.pinned && existing.trashed == note.trashed { continue }
                note.id = UUID()
                note.document = MarkdownNote(note.document.markdown)
            }
            notes.append(note)
        }
        if currentID == nil { currentID = matching(.recent).first?.id }
    }
}

private extension URL {
    func startAccessingIfAvailable() -> Bool {
        #if os(iOS) || os(macOS)
        startAccessingSecurityScopedResource()
        #else
        false
        #endif
    }

    func stopAccessingIfAvailable() {
        #if os(iOS) || os(macOS)
        stopAccessingSecurityScopedResource()
        #endif
    }
}

enum NotebookExport {
    static func write(_ data: Data, name: String, extension fileExtension: String) throws -> URL {
        let ascii = name.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US"))
        let safe = ascii.unicodeScalars.map { scalar -> Character in
            guard scalar.value < 128, CharacterSet.alphanumerics.union(.init(charactersIn: "-_ ")).contains(scalar) else { return "-" }
            return Character(String(scalar))
        }
        let basename = String(safe.prefix(75)).trimmingCharacters(in: .whitespacesAndNewlines)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(basename.isEmpty ? "Note" : basename).appendingPathExtension(fileExtension)
        try data.write(to: url, options: .atomic)
        return url
    }
}
