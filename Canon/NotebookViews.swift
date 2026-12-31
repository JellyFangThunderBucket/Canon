import SwiftUI
import UIKit

@MainActor
struct Notebook: View {
    private enum Drawer { case left, right }
    private enum Submenu: Hashable {
        case notes(NoteFilter), name(Naming)
        case code, source, find, settings, move, info
    }

    private struct MenuAnchors: PreferenceKey {
        static let defaultValue: [Submenu: Anchor<CGRect>] = [:]
        static func reduce(value: inout [Submenu: Anchor<CGRect>], nextValue: () -> [Submenu: Anchor<CGRect>]) {
            value.merge(nextValue(), uniquingKeysWith: { _, new in new })
        }
    }

    private enum Naming: Hashable {
        case note(UUID), folder(UUID?)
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
    @State private var submenu: Submenu?
    @State private var submenuAnchor: Submenu?
    @State private var previousSubmenu: Submenu?
    @State private var search = ""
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
            ZStack(alignment: .topLeading) {
                editorPage
                    .accessibilityHidden(drawer != nil)
                    .allowsHitTesting(drawer == nil)
                    .ignoresSafeArea(.keyboard, edges: .bottom)

                if let drawer {
                    menuLayer(drawer, in: geometry.size)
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

    private func menuLayer(_ side: Drawer, in size: CGSize) -> some View {
        let inset: CGFloat = 12
        let top: CGFloat = 50
        let width = min(preferredDrawerWidth, max(1, size.width - inset - 44))
        let alignment: Alignment = side == .left ? .topLeading : .topTrailing
        return ZStack(alignment: alignment) {
            Button { closeDrawer() } label: { Color.black.opacity(0.10).ignoresSafeArea() }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss drawer")

            HStack {
                if side == .right {
                    iconButton("Notebook", icon: "sidebar.left", id: "switchToNotebook") { openDrawer(.left) }
                }
                Spacer()
                if side == .left {
                    iconButton("Actions", icon: "ellipsis", id: "switchToActions") { openDrawer(.right) }
                }
            }
            .padding(.horizontal, 8)

            menuCard {
                rootMenu(side)
            }
            .frame(width: width)
            .padding(.horizontal, inset)
            .padding(.top, top)
            .padding(.bottom, inset)
            .transition(.opacity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .overlayPreferenceValue(MenuAnchors.self) { anchors in
            if let submenu, let anchor = submenuAnchor.flatMap({ anchors[$0] }) {
                GeometryReader { geometry in
                    let row = geometry[anchor]
                    let childWidth = min(width, max(1, size.width - 2 * inset - 68))
                    let beside = side == .left ? row.maxX + 6 : row.minX - childWidth - 6
                    let shifted = side == .left ? row.minX + 80 : row.maxX - childWidth - 80
                    let fitsBeside = beside >= inset && beside + childWidth <= size.width - inset
                    let x = max(inset, min(fitsBeside ? beside : shifted, size.width - childWidth - inset))
                    let room = max(1, size.height - top - inset)
                    let y = min(max(top, row.midY), size.height - inset - min(240, room))

                    menuCard {
                        submenuContent(submenu)
                    }
                    .frame(width: childWidth)
                    .frame(maxHeight: max(1, size.height - y - inset), alignment: .top)
                    .padding(.leading, x)
                    .padding(.top, y)
                    .accessibilityElement(children: .contain)
                }
            }
        }
    }

    private func menuCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        return content()
            .background(Color(uiColor: Ink.surface))
            .clipShape(shape)
            .overlay { shape.strokeBorder(Color(uiColor: Ink.border)).allowsHitTesting(false) }
            .shadow(color: .black.opacity(0.12), radius: 9, x: 0, y: 4)
    }

    private func rootMenu(_ side: Drawer) -> some View {
        VStack(spacing: 0) {
            menuHeader(side == .left ? "Notebook" : "Actions", close: { closeDrawer() })
            menuRows {
                if side == .left { notebookRows }
                else { actionsRows }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func menuRows<Rows: View>(@ViewBuilder rows: () -> Rows) -> some View {
        ViewThatFits(in: .vertical) {
            rows().fixedSize(horizontal: false, vertical: true)
            ScrollView { rows() }.scrollDismissesKeyboard(.interactively)
        }
    }

    private func menuHeader(_ title: String, back: Bool = false, close: @escaping () -> Void) -> some View {
        HStack(spacing: 0) {
            if back {
                iconButton("Back", icon: "chevron.left", id: "notebookBack", perform: close)
            }
            Text(title).font(.headline).lineLimit(1)
                .padding(.leading, back ? 0 : 12)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if !back {
                iconButton("Close drawer", icon: "xmark", id: "closeDrawer", perform: close)
            }
        }
        .padding(.trailing, 4)
        .overlay(alignment: .bottom) { Rule() }
    }

    private func menuLink(_ title: String, _ icon: String, to item: Submenu, action: (() -> Void)? = nil) -> some View {
        ActionRow(title, icon, trailing: drawer == .right ? "chevron.left" : "chevron.right") {
            if let action { action() } else { openSubmenu(item) }
        }
        .background(submenuAnchor == item ? Color(uiColor: Ink.accent).opacity(0.08) : .clear)
        .anchorPreference(key: MenuAnchors.self, value: .bounds) { [item: $0] }
    }

    private var notebookRows: some View {
        VStack(spacing: 0) {
            ActionRow("New note", "square.and.pencil") { newNote() }
            menuLink("Search", "magnifyingglass", to: .notes(.search))
            menuLink("All notes", "doc.on.doc", to: .notes(.all))
            menuLink("Recent notes", "clock", to: .notes(.recent))
            menuLink("Pinned notes", "pin", to: .notes(.pinned))
            menuLink("Trash", "trash", to: .notes(.trash))
            GroupLabel("Folders")
            menuLink("New folder", "folder.badge.plus", to: .name(.folder(nil))) {
                editName(.folder(nil), initial: "", fromRoot: true)
            }
            ForEach(store.data.folders.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { folder in
                menuLink(folder.name, "folder", to: .notes(.folder(folder.id)))
            }
        }
        .padding(.bottom, 6)
    }

    private func notesMenu(_ filter: NoteFilter) -> some View {
        VStack(spacing: 0) {
            menuHeader(filterTitle(filter), back: true, close: dismissSubmenu)
            if filter == .search {
                TextField("Search notes", text: $search)
                    .accessibilityIdentifier("searchNotes")
                    .autocorrectionDisabled()
                    .padding(10)
                Rule()
            }
            menuRows {
                VStack(spacing: 0) {
                    if case .folder(let id) = filter, let folder = store.data.folders.first(where: { $0.id == id }) {
                        ActionRow("New note", "square.and.pencil") { newNote(in: id) }
                            .accessibilityLabel("New note in folder")
                        ActionRow("Rename folder", "pencil") { editName(.folder(id), initial: folder.name) }
                        GroupLabel("Notes")
                    }
                    let notes = store.data.matching(filter, query: search)
                    if notes.isEmpty {
                        Text(filter == .search && !search.isEmpty ? "No matching notes" : "No notes")
                            .font(.subheadline)
                            .foregroundStyle(Color(uiColor: Ink.markup))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                    }
                    ForEach(notes) { item in
                        if filter == .trash { trashRow(item) }
                        else { noteRow(item) }
                    }
                }
            }
        }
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

    private var actionsRows: some View {
        VStack(spacing: 0) {
            if let note {
                GroupLabel("Note")
                menuLink("Rename note", "pencil", to: .name(.note(note.id))) {
                    editName(.note(note.id), initial: note.title, fromRoot: true)
                }
                menuLink("Find in note", "magnifyingglass", to: .find)
                ActionRow(note.pinned ? "Unpin" : "Pin", note.pinned ? "pin.slash" : "pin") {
                    store.edit(note.id) { $0.pinned.toggle() }
                }
                menuLink("Move to folder", "folder", to: .move)
                ActionRow("Duplicate note", "plus.square.on.square") {
                    store.change { $0.duplicate(note.id) }
                    closeDrawer(restore: false)
                }
                menuLink("Note information", "info.circle", to: .info)

                GroupLabel("Content")
                menuLink("Code blocks", "chevron.left.forwardslash.chevron.right", to: .code)
                menuLink("Markdown source", "doc.plaintext", to: .source)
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
            menuLink("Settings", "gearshape", to: .settings)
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

    @ViewBuilder private func submenuContent(_ item: Submenu) -> some View {
        switch item {
        case .notes(let filter):
            notesMenu(filter)
        case .name(let naming):
            VStack(spacing: 0) {
                menuHeader(naming.title, back: true, close: dismissSubmenu)
                TextField("Name", text: $name)
                    .accessibilityIdentifier("nameEntry")
                    .textFieldStyle(.roundedBorder)
                    .padding(12)
                    .onSubmit { saveName(naming) }
                Button("Save") { saveName(naming) }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        case .move:
            VStack(spacing: 0) {
                menuHeader("Move to folder", back: true, close: dismissSubmenu)
                menuRows {
                    VStack(spacing: 0) {
                        ActionRow("No folder", "doc", trailing: note?.folderID == nil ? "checkmark" : nil) { move(to: nil) }
                        ForEach(store.data.folders) { folder in
                            ActionRow(folder.name, "folder", trailing: note?.folderID == folder.id ? "checkmark" : nil) {
                                move(to: folder.id)
                            }
                        }
                    }
                }
            }
        case .info:
            if let note {
                VStack(spacing: 0) {
                    menuHeader("Note information", back: true, close: dismissSubmenu)
                    menuRows {
                        VStack(spacing: 0) {
                            InfoRow("Title", note.title)
                            InfoRow("Created", note.created.formatted(date: .abbreviated, time: .shortened))
                            InfoRow("Modified", note.modified.formatted(date: .abbreviated, time: .shortened))
                            InfoRow("Folder", store.data.folders.first { $0.id == note.folderID }?.name ?? "No folder")
                            InfoRow("Words", String(note.document.plainText.split(whereSeparator: \.isWhitespace).count))
                        }
                    }
                }
            }
        case .settings:
            NotebookSettings(store: store, close: dismissSubmenu)
                .frame(maxHeight: 420)
        case .source:
            MarkdownSourcePanel(source: note?.document.markdown ?? "") { draft in
                if let draft {
                    editor.controller?.replaceSource(draft)
                    closeDrawer()
                } else {
                    dismissSubmenu()
                }
            }
            .frame(maxHeight: 320)
        case .code:
            VStack(spacing: 0) {
                menuHeader("Code blocks", back: true, close: dismissSubmenu)
                CodeIndex(document: note?.document ?? MarkdownNote("")) { jump($0) }
            }
            .frame(maxHeight: 300)
        case .find:
            VStack(spacing: 0) {
                menuHeader("Find in note", back: true, close: dismissSubmenu)
                FindInNote(document: note?.document ?? MarkdownNote("")) { jump($0, selection: $1) }
            }
            .frame(maxHeight: 300)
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
        clearSubmenu()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { drawer = side }
    }

    private func closeDrawer(restore: Bool = true) {
        clearSubmenu()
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

    private func openSubmenu(_ item: Submenu) {
        if submenuAnchor == item { clearSubmenu(); return }
        search = ""
        previousSubmenu = nil
        submenuAnchor = item
        submenu = item
    }

    private func clearSubmenu() {
        submenu = nil
        submenuAnchor = nil
        previousSubmenu = nil
        search = ""
    }

    private func dismissSubmenu() {
        if let previousSubmenu {
            submenu = previousSubmenu
            self.previousSubmenu = nil
        } else {
            clearSubmenu()
        }
    }

    private func jump(_ block: UUID, selection: NSRange? = nil) {
        closeDrawer(restore: false)
        DispatchQueue.main.async { editor.controller?.reveal(block, selection: selection) }
    }

    private func move(to folder: UUID?) {
        if let id = note?.id { store.edit(id) { $0.folderID = folder } }
        dismissSubmenu()
    }

    private func editName(_ target: Naming, initial: String, fromRoot: Bool = false) {
        name = initial
        if fromRoot {
            openSubmenu(.name(target))
        } else {
            previousSubmenu = submenu
            submenu = .name(target)
        }
    }

    private func saveName(_ naming: Naming) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        switch naming {
        case .note(let id):
            store.edit(id) { $0.title = trimmed }
            dismissSubmenu()
        case .folder(let id):
            if let id {
                store.change { data in
                    if let index = data.folders.firstIndex(where: { $0.id == id }) {
                        data.folders[index].name = trimmed
                    }
                }
                dismissSubmenu()
            } else {
                let folder = NoteFolder(name: trimmed)
                store.change { $0.folders.append(folder) }
                submenu = .notes(.folder(folder.id))
            }
        }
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
                Text("Markdown source").font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Save") { finish(draft) }.frame(minHeight: 44)
                    .accessibilityIdentifier("saveMarkdownSource")
            }
            .padding(.horizontal, 12)
            Rule()
            SourceTextView(text: $draft)
                .padding(10)
        }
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
