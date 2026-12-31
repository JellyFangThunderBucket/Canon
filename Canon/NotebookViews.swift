import SwiftUI
import UIKit

@MainActor
struct Notebook: View {
    private enum Drawer { case left, right }
    private enum Panel: String, Identifiable {
        case code, source, find, settings
        var id: Self { self }
    }
    private enum Naming: Identifiable {
        case note(UUID), folder(UUID?)
        var id: String {
            switch self {
            case .note(let id): return "note-" + id.uuidString
            case .folder(let id): return "folder-" + (id?.uuidString ?? "new")
            }
        }
        var title: String {
            switch self {
            case .note: return "Rename note"
            case .folder(let id): return id == nil ? "New folder" : "Rename folder"
            }
        }
    }

    @StateObject private var store = NotebookStore()
    @StateObject private var editor = EditorLink()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var preferredDrawerWidth: CGFloat = 264
    @State private var drawer: Drawer?
    @State private var noteInfoPresented = false
    @State private var filter: NoteFilter?
    @State private var search = ""
    @State private var panel: Panel?
    @State private var onPanelDismiss: (() -> Void)?
    @State private var naming: Naming?
    @State private var name = ""
    @State private var confirmingDelete: SavedNote?
    @State private var undoDeletion: (() -> Void)?
    @State private var undoNoticeID: UUID?

    private var note: SavedNote? { store.data.current }
    private var colorScheme: ColorScheme? {
        switch store.data.settings.appearance {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }

    var body: some View {
        GeometryReader { geometry in
            let drawerWidth = min(preferredDrawerWidth, max(1, geometry.size.width - 48))
            ZStack(alignment: drawer == .right ? .topTrailing : .topLeading) {
                editorPage
                    .accessibilityHidden(drawer != nil)
                    .allowsHitTesting(drawer == nil)
                    .ignoresSafeArea(.keyboard, edges: .bottom)

                if let drawer {
                    Button { closeDrawer() } label: { Color.black.opacity(0.22).ignoresSafeArea() }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Dismiss drawer")
                    HStack {
                        if drawer == .right {
                            iconButton("Notebook", icon: "sidebar.left", id: "switchToNotebook") { openDrawer(.left) }
                        }
                        Spacer()
                        if drawer == .left {
                            iconButton("Actions", icon: "ellipsis", id: "switchToActions") { openDrawer(.right) }
                        }
                    }
                    .padding(.horizontal, 8)
                    .frame(maxHeight: .infinity, alignment: .top)
                    if drawer == .left {
                        notebookDrawer.frame(width: drawerWidth)
                            .transition(.move(edge: .leading))
                    } else {
                        actionsDrawer.frame(width: drawerWidth)
                            .transition(.move(edge: .trailing))
                    }
                }
            }
            .overlay(alignment: .bottom) {
                if drawer == nil { undoNotice }
            }
        }
        .background(Color(uiColor: Ink.paper).ignoresSafeArea())
        .foregroundStyle(Color(uiColor: Ink.text))
        .tint(Color(uiColor: Ink.accent))
        .preferredColorScheme(colorScheme)
        .sheet(item: $panel, onDismiss: finishPanel) { item in
            panelContent(item)
                .background(Color(uiColor: Ink.paper))
                .presentationBackground(Color(uiColor: Ink.paper))
                .preferredColorScheme(colorScheme)
        }
        .alert(naming?.title ?? "Name",
               isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } }),
               presenting: naming) { target in
            TextField("Name", text: $name).accessibilityIdentifier("nameEntry")
            Button("Cancel", role: .cancel) { naming = nil }
            Button("Save") { saveName(target) }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } message: { _ in EmptyView() }
        .alert("Delete permanently?",
               isPresented: Binding(get: { confirmingDelete != nil }, set: { if !$0 { confirmingDelete = nil } }),
               presenting: confirmingDelete) { target in
            Button("Cancel", role: .cancel) { confirmingDelete = nil }
            Button("Delete permanently", role: .destructive) {
                store.change { $0.notes.removeAll { $0.id == target.id && $0.trashed != nil } }
                confirmingDelete = nil
            }
        } message: { target in
            Text("This deletes “\(target.title)” from Trash.")
        }
        .alert("Local notebook", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("OK", role: .cancel) { store.error = nil }
        } message: { Text(store.error ?? "") }
        .onChange(of: note?.id) { _, _ in dismissUndoNotice() }
    }

    private var editorPage: some View {
        VStack(spacing: 0) {
            navigation
            if let note {
                NotebookSurface(note: note, settings: store.data.settings, isDrawerVisible: drawer != nil, link: editor,
                                onChange: { document in
                                    dismissUndoNotice()
                                    store.edit(note.id) { $0.document = document }
                                },
                                onDeletion: { action in showUndoNotice(action) })
                    .id(note.id)
            } else {
                VStack {
                    Spacer()
                    Button { store.change { $0.newNote() } } label: {
                        Label("New note", systemImage: "square.and.pencil")
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder private var undoNotice: some View {
        if let undoDeletion, let notice = undoNoticeID {
            HStack {
                Text("Code block deleted").font(.footnote)
                Spacer()
                Button("Undo") { dismissUndoNotice(); undoDeletion() }.fontWeight(.semibold)
                Button(action: dismissUndoNotice) {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }.accessibilityLabel("Dismiss undo notice")
            }
            .padding(.leading, 16)
            .background(Color(uiColor: Ink.surface))
            .overlay(alignment: .top) { Rule() }
            .task(id: notice) {
                try? await Task.sleep(for: .seconds(6))
                if !Task.isCancelled && notice == undoNoticeID { dismissUndoNotice() }
            }
        }
    }

    private var navigation: some View {
        HStack(spacing: 0) {
            iconButton("Notebook", icon: "sidebar.left", id: "notebookDrawer") { openDrawer(.left) }
            Spacer(minLength: 6)
            Text(note?.title == "Untitled" || note == nil ? "kanōn." : note?.title ?? "kanōn.")
                .font(.system(.headline, design: .serif, weight: .semibold))
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("currentNoteTitle")
            Spacer(minLength: 6)
            iconButton("Actions", icon: "ellipsis", id: "actionsDrawer") { openDrawer(.right) }
        }
        .padding(.horizontal, 8)
        .overlay(alignment: .bottom) { Rule() }
    }

    private func iconButton(_ name: String, icon: String, id: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color(uiColor: Ink.accent))
        .accessibilityLabel(name)
        .accessibilityIdentifier(id)
    }

    private func drawerHeader(_ title: String, back: (() -> Void)? = nil) -> some View {
        HStack(spacing: 0) {
            if let back { iconButton("Back", icon: "chevron.left", id: "notebookBack", perform: back) }
            Text(title).font(.headline).lineLimit(1)
                .padding(.leading, back == nil ? 12 : 0)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            iconButton("Close drawer", icon: "xmark", id: "closeDrawer") { closeDrawer() }
        }
        .padding(.trailing, 4)
        .overlay(alignment: .bottom) { Rule() }
    }

    private var notebookDrawer: some View {
        VStack(spacing: 0) {
            drawerHeader(filter.map(filterTitle) ?? "Notebook", back: filter == nil ? nil : { filter = nil; search = "" })
            if filter == .search {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color(uiColor: Ink.markup))
                    TextField("Search notes", text: $search)
                        .accessibilityIdentifier("searchNotes")
                        .autocorrectionDisabled()
                }
                .padding(12)
                .background(Color(uiColor: Ink.paper), in: RoundedRectangle(cornerRadius: 5))
                .padding(12)
                Rule()
            }
            ViewThatFits(in: .vertical) {
                notebookRows.fixedSize(horizontal: false, vertical: true)
                ScrollView { notebookRows }.scrollDismissesKeyboard(.interactively)
            }
        }
        .background(Color(uiColor: Ink.surface).ignoresSafeArea(edges: [.top, .leading]))
        .overlay(alignment: .trailing) { Rule(vertical: true) }
        .accessibilityElement(children: .contain)
    }

    private var notebookRows: some View {
        VStack(spacing: 0) {
            if let filter {
                if case .folder(let id) = filter, let folder = store.data.folders.first(where: { $0.id == id }) {
                    ActionRow("New note", "square.and.pencil") { newNote(in: id) }
                    ActionRow("Rename folder", "pencil") { editName(.folder(id), initial: folder.name) }
                    GroupLabel("Notes")
                }
                let notes = store.data.matching(filter, query: search)
                if notes.isEmpty {
                    Text(filter == .search && !search.isEmpty ? "No matching notes" : "No notes")
                        .font(.subheadline).foregroundStyle(Color(uiColor: Ink.markup))
                        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                }
                ForEach(notes) { item in
                    if filter == .trash { trashRow(item) }
                    else { noteRow(item) }
                }
            } else {
                ActionRow("New note", "square.and.pencil") { newNote() }
                ActionRow("Search", "magnifyingglass") { filter = .search }
                ActionRow("All notes", "doc.on.doc") { filter = .all }
                ActionRow("Recent notes", "clock") { filter = .recent }
                ActionRow("Pinned notes", "pin") { filter = .pinned }
                ActionRow("Trash", "trash") { filter = .trash }
                GroupLabel("Folders")
                ActionRow("New folder", "folder.badge.plus") { editName(.folder(nil), initial: "") }
                ForEach(store.data.folders.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { folder in
                    ActionRow(folder.name, "folder", trailing: "chevron.right") { filter = .folder(folder.id) }
                        .contextMenu {
                            Button("Rename folder", systemImage: "pencil") {
                                editName(.folder(folder.id), initial: folder.name)
                            }
                        }
                }
            }
        }
        .padding(.bottom, 6)
    }

    private func noteRow(_ item: SavedNote) -> some View {
        Button {
            store.change { $0.open(item.id) }
            closeDrawer(restore: editor.suspended?.note == item.id)
        } label: { noteSummary(item, selected: item.id == note?.id) }
        .buttonStyle(.plain)
        .accessibilityIdentifier("noteRow-\(item.title)")
        .overlay(alignment: .bottom) { Rule() }
        .contextMenu {
            Button(item.pinned ? "Unpin" : "Pin", systemImage: item.pinned ? "pin.slash" : "pin") {
                store.edit(item.id) { $0.pinned.toggle() }
            }
            Button("Rename note", systemImage: "pencil") { editName(.note(item.id), initial: item.title) }
            Button("Move to Trash", systemImage: "trash", role: .destructive) {
                store.change { $0.trash(item.id) }
            }
        }
    }

    private func trashRow(_ item: SavedNote) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            noteSummary(item, selected: false)
            HStack(spacing: 16) {
                Button("Restore") {
                    store.change { $0.restore(item.id) }
                    closeDrawer(restore: false)
                }
                .accessibilityIdentifier("restoreNote")
                Button("Delete permanently", role: .destructive) { confirmingDelete = item }
            }
            .font(.footnote.weight(.medium))
            .buttonStyle(.borderless)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
        .overlay(alignment: .bottom) { Rule() }
    }

    private func noteSummary(_ item: SavedNote, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(item.title).font(.body.weight(.medium)).lineLimit(1)
                if item.pinned { Image(systemName: "pin.fill").font(.caption).foregroundStyle(Color(uiColor: Ink.accent)) }
                Spacer(minLength: 8)
                Text(item.modified, format: .dateTime.month(.abbreviated).day())
                    .font(.caption).foregroundStyle(Color(uiColor: Ink.markup))
            }
            if !item.preview.isEmpty {
                Text(item.preview).font(.footnote).lineLimit(2).foregroundStyle(Color(uiColor: Ink.markup))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? Color(uiColor: Ink.accent).opacity(0.08) : Color.clear)
        .contentShape(Rectangle())
    }

    private var actionsDrawer: some View {
        VStack(spacing: 0) {
            drawerHeader("Actions")
            ViewThatFits(in: .vertical) {
                actionsRows.fixedSize(horizontal: false, vertical: true)
                ScrollView { actionsRows }
            }
        }
        .background(Color(uiColor: Ink.surface).ignoresSafeArea(edges: [.top, .trailing]))
        .overlay(alignment: .leading) { Rule(vertical: true) }
        .accessibilityElement(children: .contain)
    }

    private var actionsRows: some View {
        VStack(spacing: 0) {
            if let note {
                GroupLabel("Note")
                ActionRow("Rename note", "pencil") { editName(.note(note.id), initial: note.title) }
                ActionRow("Find in note", "magnifyingglass") { present(.find) }
                ActionRow(note.pinned ? "Unpin" : "Pin", note.pinned ? "pin.slash" : "pin") {
                    store.edit(note.id) { $0.pinned.toggle() }
                }
                Menu {
                    Button("No folder", systemImage: note.folderID == nil ? "checkmark" : "doc") { move(to: nil) }
                    ForEach(store.data.folders) { folder in
                        Button(folder.name, systemImage: note.folderID == folder.id ? "checkmark" : "folder") {
                            move(to: folder.id)
                        }
                    }
                } label: {
                    ActionLabel("Move to folder", icon: "folder", trailing: "chevron.right")
                }
                .buttonStyle(.plain)
                ActionRow("Duplicate note", "plus.square.on.square") {
                    store.change { $0.duplicate(note.id) }
                    closeDrawer(restore: false)
                }
                ActionRow("Note information", "info.circle", trailing: "chevron.right") { noteInfoPresented = true }
                    .popover(isPresented: $noteInfoPresented) {
                        ScrollView {
                            VStack(spacing: 0) {
                                InfoRow("Title", note.title)
                                InfoRow("Created", note.created.formatted(date: .abbreviated, time: .shortened))
                                InfoRow("Modified", note.modified.formatted(date: .abbreviated, time: .shortened))
                                InfoRow("Folder", store.data.folders.first { $0.id == note.folderID }?.name ?? "No folder")
                                InfoRow("Words", String(note.document.plainText.split(whereSeparator: \.isWhitespace).count))
                            }
                        }
                        .frame(idealWidth: 260, idealHeight: 225)
                        .presentationBackground(Color(uiColor: Ink.surface))
                        .presentationCompactAdaptation(.popover)
                    }

                GroupLabel("Content")
                ActionRow("Code blocks", "chevron.left.forwardslash.chevron.right") { present(.code) }
                ActionRow("Markdown source", "doc.plaintext") { present(.source) }
                ActionRow("Copy entire note", "doc.on.doc") {
                    UIPasteboard.general.string = note.document.markdown
                    UIAccessibility.post(notification: .announcement, argument: "Note copied")
                    closeDrawer()
                }

                GroupLabel("Export")
                ShareLink(item: ExportMarkdown(text: note.document.markdown, name: note.title),
                          preview: SharePreview(note.title + ".md")) {
                    ActionLabel("Export Markdown", icon: "square.and.arrow.up")
                }.buttonStyle(.plain).accessibilityIdentifier("exportMarkdown")
                ShareLink(item: ExportPlainText(text: note.document.plainText, name: note.title),
                          preview: SharePreview(note.title + ".txt")) {
                    ActionLabel("Export plain text", icon: "text.alignleft")
                }.buttonStyle(.plain)
                ShareLink(item: note.document.plainText) { ActionLabel("Share", icon: "square.and.arrow.up") }
                    .buttonStyle(.plain)
            }

            GroupLabel("Application")
            ActionRow("Settings", "gearshape") { present(.settings) }
            if let note {
                Spacer().frame(height: 8)
                ActionRow("Move to Trash", "trash", destructive: true) {
                    store.change { $0.trash(note.id) }
                    closeDrawer(restore: false)
                }
            }
        }
        .padding(.bottom, 6)
    }

    @ViewBuilder private func panelContent(_ item: Panel) -> some View {
        switch item {
        case .settings:
            NotebookSettings(store: store) { panel = nil }
        case .source:
            MarkdownSourcePanel(source: note?.document.markdown ?? "") { draft in
                if let draft { editor.controller?.replaceSource(draft) }
                panel = nil
            }
        case .code:
            PanelFrame(title: "Code blocks", close: { panel = nil }) {
                CodeIndex(document: note?.document ?? MarkdownNote("")) { jump($0) }
            }
        case .find:
            PanelFrame(title: "Find in note", close: { panel = nil }) {
                FindInNote(document: note?.document ?? MarkdownNote("")) { jump($0, selection: $1) }
            }
        }
    }

    private func filterTitle(_ filter: NoteFilter) -> String {
        switch filter {
        case .all: return "All notes"
        case .recent: return "Recent notes"
        case .pinned: return "Pinned notes"
        case .search: return "Search"
        case .trash: return "Trash"
        case .folder(let id): return store.data.folders.first { $0.id == id }?.name ?? "Folder"
        }
    }

    private func openDrawer(_ side: Drawer) {
        if drawer == side { closeDrawer(); return }
        if drawer == nil { suspendEditor() }
        filter = nil
        search = ""
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { drawer = side }
    }

    private func closeDrawer(restore: Bool = true) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { drawer = nil }
        if restore { resumeEditor() }
        else { editor.suspended = nil }
    }

    private func suspendEditor() {
        if let note, let bookmark = editor.controller?.suspendEditing() {
            editor.suspended = (note.id, bookmark)
        }
    }

    private func resumeEditor() {
        let saved = editor.suspended
        editor.suspended = nil
        guard let saved, saved.note == note?.id else { return }
        DispatchQueue.main.async { editor.controller?.restoreEditing(saved.position) }
    }

    private func newNote(in folder: UUID? = nil) {
        store.change { $0.newNote(folderID: folder) }
        closeDrawer(restore: false)
    }

    private func present(_ item: Panel) {
        if drawer == nil { suspendEditor() }
        drawer = nil
        panel = item
    }

    private func finishPanel() {
        if let finish = onPanelDismiss {
            onPanelDismiss = nil
            editor.suspended = nil
            DispatchQueue.main.async(execute: finish)
        } else {
            resumeEditor()
        }
    }

    private func jump(_ block: UUID, selection: NSRange? = nil) {
        onPanelDismiss = { editor.controller?.reveal(block, selection: selection) }
        panel = nil
    }

    private func move(to folder: UUID?) {
        if let id = note?.id { store.edit(id) { $0.folderID = folder } }
    }

    private func editName(_ target: Naming, initial: String) {
        name = initial
        naming = target
    }

    private func saveName(_ naming: Naming) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        switch naming {
        case .note(let id): store.edit(id) { $0.title = trimmed }
        case .folder(let id):
            store.change { data in
                if let id, let index = data.folders.firstIndex(where: { $0.id == id }) {
                    data.folders[index].name = trimmed
                } else {
                    let folder = NoteFolder(name: trimmed)
                    data.folders.append(folder)
                    filter = .folder(folder.id)
                }
            }
        }
        self.naming = nil
    }

    private func showUndoNotice(_ action: @escaping () -> Void) {
        undoDeletion = action
        undoNoticeID = UUID()
    }

    private func dismissUndoNotice() {
        undoDeletion = nil
        undoNoticeID = nil
    }
}

private struct MarkdownSourcePanel: View {
    @State private var draft: String
    let finish: (String?) -> Void

    init(source: String, finish: @escaping (String?) -> Void) {
        _draft = State(initialValue: source)
        self.finish = finish
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Cancel") { finish(nil) }.frame(minHeight: 44)
                Spacer()
                Text("Markdown source").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Save") { finish(draft) }.frame(minHeight: 44)
                    .accessibilityIdentifier("saveMarkdownSource")
            }
            .padding(.horizontal, 12)
            Rule()
            SourceTextView(text: $draft)
                .padding(10)
        }
        .interactiveDismissDisabled()
    }
}

private struct SourceTextView: UIViewRepresentable {
    @Binding var text: String

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textColor = Ink.text
        view.tintColor = Ink.accent
        view.font = UIFontMetrics(forTextStyle: .body)
            .scaledFont(for: .monospacedSystemFont(ofSize: 16, weight: .regular))
        view.adjustsFontForContentSizeCategory = true
        view.autocorrectionType = .no
        view.spellCheckingType = .no
        view.autocapitalizationType = .none
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.keyboardDismissMode = .interactive
        view.accessibilityIdentifier = "markdownSource"
        view.accessibilityLabel = "Markdown source"
        view.text = text
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        if view.markedTextRange == nil, !(view.text ?? "").utf16.elementsEqual(text.utf16) {
            view.text = text
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: SourceTextView
        init(_ parent: SourceTextView) { self.parent = parent }

        func textViewDidChange(_ textView: UITextView) {
            parent.text = textView.text
        }
    }
}

struct Rule: View {
    var vertical = false
    var body: some View {
        Rectangle().fill(Color(uiColor: Ink.border))
            .frame(width: vertical ? 0.75 : nil, height: vertical ? nil : 0.75)
            .accessibilityHidden(true)
    }
}

struct GroupLabel: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title.uppercased()).font(.caption2.weight(.semibold)).tracking(0.9)
            .foregroundStyle(Color(uiColor: Ink.markup))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 12).padding(.top, 9).padding(.bottom, 3)
            .accessibilityAddTraits(.isHeader)
    }
}

struct ActionLabel: View {
    let title: String
    let icon: String
    var trailing: String?
    var destructive = false

    init(_ title: String, icon: String, trailing: String? = nil, destructive: Bool = false) {
        self.title = title
        self.icon = icon
        self.trailing = trailing
        self.destructive = destructive
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 15)).frame(width: 20)
                .foregroundStyle(Color(uiColor: destructive ? .systemRed : Ink.accent))
                .accessibilityHidden(true)
            Text(title).font(.subheadline)
            Spacer(minLength: 8)
            if let trailing {
                Image(systemName: trailing).font(.caption2.weight(.semibold))
                    .foregroundStyle(Color(uiColor: Ink.markup))
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(Color(uiColor: destructive ? .systemRed : Ink.text))
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.horizontal, 12)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) { Rule().padding(.leading, 40) }
    }
}

struct ActionRow: View {
    let title: String
    let icon: String
    let trailing: String?
    let destructive: Bool
    let action: () -> Void

    init(_ title: String, _ icon: String, trailing: String? = nil, destructive: Bool = false,
         action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.trailing = trailing
        self.destructive = destructive
        self.action = action
    }

    var body: some View {
        Button(role: destructive ? .destructive : nil, action: action) {
            ActionLabel(title, icon: icon, trailing: trailing, destructive: destructive)
        }.buttonStyle(.plain)
    }
}

struct PanelFrame<Content: View>: View {
    let title: String
    let close: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color(uiColor: Ink.accent))
                .accessibilityLabel("Close")
                .accessibilityIdentifier("closePanel")
            }
            .padding(.leading, 16)
            .padding(.trailing, 5)
            .overlay(alignment: .bottom) { Rule() }
            content
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color(uiColor: Ink.text))
        .background(Color(uiColor: Ink.paper).ignoresSafeArea())
    }
}

struct InfoRow: View {
    let title: String
    let value: String
    init(_ title: String, _ value: String) { self.title = title; self.value = value }
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(Color(uiColor: Ink.markup)).multilineTextAlignment(.trailing)
        }
        .frame(minHeight: 44)
        .font(.subheadline)
        .padding(.horizontal, 16)
        .overlay(alignment: .bottom) { Rule().padding(.leading, 16) }
    }
}

private struct CodeIndex: View {
    let document: MarkdownNote
    let jump: (UUID) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                if !document.blocks.contains(where: { if case .code = $0.content { return true }; return false }) {
                    Text("No code blocks").foregroundStyle(Color(uiColor: Ink.markup)).padding(16)
                }
                ForEach(document.blocks) { block in
                    if case .code(let fence) = block.content {
                        HStack(spacing: 4) {
                            Button { jump(block.id) } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(Ink.languageNames[fence.language.lowercased()] ?? (fence.language.isEmpty ? "Plain text" : fence.language))
                                        .font(.subheadline.weight(.medium))
                                    Text(verbatim: fence.text.isEmpty ? "Empty" : String(fence.text.prefix(160)))
                                        .font(.system(.footnote, design: .monospaced))
                                        .lineLimit(2)
                                        .foregroundStyle(Color(uiColor: Ink.markup))
                                }
                                .padding(.vertical, 9)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("jumpToCode")
                            Button {
                                UIPasteboard.general.string = fence.text
                                UIAccessibility.post(notification: .announcement, argument: "Code copied")
                            } label: {
                                Image(systemName: "doc.on.doc").frame(width: 44, height: 44)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Color(uiColor: Ink.accent))
                            .accessibilityLabel("Copy code")
                            .accessibilityIdentifier("indexCopyCode")
                        }
                        .padding(.leading, 16).padding(.trailing, 6)
                        .overlay(alignment: .bottom) { Rule().padding(.leading, 16) }
                    }
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct FindInNote: View {
    struct Match: Identifiable {
        let block: UUID
        let range: NSRange
        let preview: String
        var id: String { "\(block)-\(range.location)" }
    }

    let document: MarkdownNote
    let jump: (UUID, NSRange) -> Void
    @State private var search = ""

    private var matches: [Match] {
        document.matches(search).map { Match(block: $0.block, range: $0.range, preview: $0.preview) }
    }

    var body: some View {
        VStack(spacing: 0) {
            TextField("Find text", text: $search).accessibilityIdentifier("findInNote")
                .autocorrectionDisabled()
                .padding(11)
                .background(Color(uiColor: Ink.surface), in: RoundedRectangle(cornerRadius: 5))
                .padding(12)
            Rule()
            ScrollView {
                LazyVStack(spacing: 0) {
                    let results = matches
                    if results.isEmpty && !search.isEmpty {
                        Text("No matches").font(.subheadline).foregroundStyle(Color(uiColor: Ink.markup)).padding(16)
                    }
                    ForEach(results) { match in
                        Button { jump(match.block, match.range) } label: {
                            Text(verbatim: match.preview).font(.subheadline).lineLimit(2)
                                .padding(.horizontal, 16)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .overlay(alignment: .bottom) { Rule() }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }
}
