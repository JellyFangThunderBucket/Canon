import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers
import UIKit

@main
struct CanonApp: App {
    var body: some Scene {
        WindowGroup { Notebook() }
    }
}

@MainActor
final class NotebookStore: ObservableObject {
    @Published private(set) var data = NotebookData()
    @Published var error: String?
    private let directory: URL
    private var readable = true

    init() {
        var directory = URL.applicationSupportDirectory.appendingPathComponent("Canon", isDirectory: true)
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if let identifier = environment["CANON_TEST_NOTE_ID"], let uuid = UUID(uuidString: identifier) {
            directory.appendPathComponent(uuid.uuidString, isDirectory: true)
            if let source = environment["CANON_TEST_LEGACY_MARKDOWN"],
               !FileManager.default.fileExists(atPath: directory.appendingPathComponent("Note.md").path) {
                try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try? source.write(to: directory.appendingPathComponent("Note.md"), atomically: true, encoding: .utf8)
            }
        }
        #endif
        self.directory = directory
        do { data = try NotebookData.load(from: directory) }
        catch {
            readable = false
            self.error = "Kanōn couldn’t open the notebook. Local saving is paused to protect the existing files."
        }
    }

    func change(_ update: (inout NotebookData) -> Void) {
        var updated = data
        update(&updated)
        guard updated != data else { return }
        data = updated
        guard readable else { return }
        do { try updated.save(to: directory) }
        catch { self.error = "Kanōn couldn’t save the latest changes. Export your notes to keep a backup." }
    }

    func edit(_ id: UUID, _ update: (inout SavedNote) -> Void) {
        change { data in
            guard let index = data.notes.firstIndex(where: { $0.id == id && $0.trashed == nil }) else { return }
            let before = data.notes[index]
            update(&data.notes[index])
            if data.notes[index] != before { data.notes[index].modified = Date() }
        }
    }

    func setting<Value>(_ key: WritableKeyPath<EditorSettings, Value>) -> Binding<Value> {
        Binding(get: { self.data.settings[keyPath: key] },
                set: { value in self.change { $0.settings[keyPath: key] = value } })
    }
}

@MainActor
final class EditorLink: ObservableObject {
    weak var controller: NotebookController?
    var suspended: (note: UUID, position: NotebookController.EditorBookmark)?
}

struct NotebookSurface: UIViewControllerRepresentable {
    let note: SavedNote
    let settings: EditorSettings
    let link: EditorLink
    let onChange: (MarkdownNote) -> Void
    let onFormatting: () -> Void
    let onDeletion: (@escaping () -> Void) -> Void

    func makeUIViewController(context: Context) -> NotebookController {
        let controller = NotebookController(document: note.document, settings: settings, onChange: onChange)
        link.controller = controller
        controller.requestFormatting = onFormatting
        controller.blockWasDeleted = onDeletion
        return controller
    }

    func updateUIViewController(_ controller: NotebookController, context: Context) {
        link.controller = controller
        controller.requestFormatting = onFormatting
        controller.blockWasDeleted = onDeletion
        controller.applySettings(settings)
    }
}

struct ExportMarkdown: Transferable {
    let text: String
    let name: String
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: UTType(filenameExtension: "md") ?? .plainText) { file in
            SentTransferredFile(try NotebookExport.write(Data(file.text.utf8), name: file.name, extension: "md"))
        }
    }
}

struct ExportPlainText: Transferable {
    let text: String
    let name: String
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { file in
            SentTransferredFile(try NotebookExport.write(Data(file.text.utf8), name: file.name, extension: "txt"))
        }
    }
}

struct ExportBackup: Transferable {
    let data: NotebookData
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { backup in
            SentTransferredFile(try NotebookExport.write(backup.data.encoded(), name: "Kanon-backup", extension: "json"))
        }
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
