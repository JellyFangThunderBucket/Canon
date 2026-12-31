import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

@main
struct CanonApp: App {
    var body: some Scene {
        WindowGroup {
            Notebook()
                .preferredColorScheme(.light)
        }
    }
}

private struct Notebook: View {
    @StateObject private var storage = NoteStorage()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Canon")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                ShareLink(item: MarkdownExport(text: storage.markdown),
                          preview: SharePreview("Canon.md")) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.body.weight(.medium))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Export Markdown")
                .accessibilityIdentifier("exportMarkdown")
            }
            .foregroundStyle(Color(uiColor: Ink.text))
            .tint(Color(uiColor: Ink.green))
            .padding(.leading, 22)
            .padding(.trailing, 12)
            .background(alignment: .bottom) {
                Rectangle()
                    .fill(Color(uiColor: Ink.border))
                    .frame(height: 1 / UIScreen.main.scale)
            }

            NotebookSurface(source: storage.initialMarkdown) { storage.update($0) }
        }
        .background(Color(uiColor: Ink.paper).ignoresSafeArea())
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .alert("Local note", isPresented: $storage.showError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(storage.errorMessage)
        }
    }
}

private struct NotebookSurface: UIViewControllerRepresentable {
    let source: String
    let onChange: (String) -> Void

    func makeUIViewController(context: Context) -> NotebookController {
        NotebookController(source: source, onChange: onChange)
    }

    func updateUIViewController(_ controller: NotebookController, context: Context) {}
}

private struct MarkdownExport: Transferable {
    let text: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: UTType(filenameExtension: "md") ?? .plainText) { export in
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = directory.appendingPathComponent("Canon.md")
            try export.text.write(to: file, atomically: true, encoding: .utf8)
            return SentTransferredFile(file)
        }
    }
}

@MainActor
private final class NoteStorage: ObservableObject {
    @Published private(set) var markdown: String
    @Published var showError = false
    private(set) var errorMessage = ""
    let initialMarkdown: String
    private let file: URL
    private var canWrite = true

    init() {
        var directory = URL.applicationSupportDirectory.appendingPathComponent("Canon", isDirectory: true)
        #if DEBUG
        if let identifier = ProcessInfo.processInfo.environment["CANON_TEST_NOTE_ID"],
           let uuid = UUID(uuidString: identifier) {
            directory.appendPathComponent(uuid.uuidString, isDirectory: true)
        }
        #endif
        file = directory.appendingPathComponent("Note.md")
        let restored: String
        do {
            restored = try String(contentsOf: file, encoding: .utf8)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            restored = ""
        } catch {
            restored = ""
            canWrite = false
            errorMessage = "Canon couldn’t open the saved note. You can write and export Markdown, but local saving is paused to protect the saved file."
            showError = true
        }
        initialMarkdown = restored
        markdown = restored
    }

    func update(_ source: String) {
        guard source != markdown else { return }
        markdown = source
        guard canWrite else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try source.write(to: file, atomically: true, encoding: .utf8)
        } catch {
            if errorMessage.isEmpty {
                errorMessage = "Canon couldn’t save this edit. You can export the current note from the share button."
                showError = true
            }
        }
    }
}
