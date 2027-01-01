import SwiftUI
import UIKit

@MainActor
struct Notebook: View {
    private enum Drawer { case left, right }
    private enum Page: Equatable { case library(NoteFilter), settings, source }
    private enum Submenu: Hashable {
        case notes(NoteFilter), name(Naming)
        case code, find, move, info
    }

    private enum TrashConfirmation {
        case note(SavedNote), empty

        var title: String {
            switch self {
            case .note: "Delete permanently?"
            case .empty: "Empty Trash?"
            }
        }

        var message: String {
            switch self {
            case .note(let note): "Delete “\(note.title)” from Trash?"
            case .empty: "Permanently delete all notes in Trash?"
            }
        }

        var action: String {
            switch self {
            case .note: "Delete permanently"
            case .empty: "Empty Trash"
            }
        }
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
    @State private var page: Page?
    @State private var previousPage: Page?
    @State private var drawer: Drawer?
    @State private var submenu: Submenu?
    @State private var submenuAnchor: Submenu?
    @State private var previousSubmenu: Submenu?
    @State private var search = ""
    @State private var name = ""
    @State private var confirmingDelete: TrashConfirmation?
    @State private var libraryNaming: Naming?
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
                    .opacity(page == nil ? 1 : 0)
                    .accessibilityHidden(drawer != nil || page != nil)
                    .allowsHitTesting(drawer == nil && page == nil)
                    .ignoresSafeArea(.keyboard, edges: .bottom)

                if let page {
                    pageContent(page)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .background(Color(uiColor: Ink.paper))
                        .accessibilityHidden(drawer != nil || confirmingDelete != nil)
                        .allowsHitTesting(drawer == nil && confirmingDelete == nil)
                }

                if let drawer {
                    menuLayer(drawer, in: geometry.size)
                }
                if let confirmingDelete {
                    trashConfirmation(confirmingDelete)
                }
            }
            .overlay(alignment: .bottom) {
                if drawer == nil && page == nil { undoNotice }
            }
        }
        .background(Color(uiColor: Ink.paper).ignoresSafeArea())
        .foregroundStyle(Color(uiColor: Ink.text))
        .tint(Color(uiColor: Ink.accent))
        .preferredColorScheme(colorScheme)
        .alert("Local notebook", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("OK", role: .cancel) { store.error = nil }
        } message: { Text(store.error ?? "") }
        .onChange(of: note?.id) { _, _ in dismissUndoNotice() }
    }

    private var editorPage: some View {
        VStack(spacing: 0) {
            navigation
            if let note {
                NotebookSurface(note: note, settings: store.data.settings, isDrawerVisible: drawer != nil,
                                isEditorVisible: page == nil, link: editor,
                                onChange: { document in
                                    dismissUndoNotice()
                                    store.edit(note.id) { $0.document = document }
                                },
                                onDeletion: { action in showUndoNotice(action) }, onCommand: runCommand)
                    .id(note.id)
            } else {
                VStack {
                    Spacer()
                    Button("New note") { newNote() }.buttonStyle(RectangularButton())
                        .keyboardShortcut("n", modifiers: .command)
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
        ZStack {
            Text(note?.title == "Untitled" || note == nil ? "kanōn." : note?.title ?? "kanōn.")
                .font(.custom("Baskerville-SemiBold", size: 21, relativeTo: .headline))
                .lineLimit(1)
                .padding(.horizontal, 96)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("currentNoteTitle")
            HStack(spacing: 0) {
                iconButton("Notebook", icon: "sidebar.left", id: "notebookDrawer") { openDrawer(.left) }
                iconButton("Note library", icon: "list.bullet", id: "noteLibrary") { showPage(.library(.all)) }
                Spacer(minLength: 0)
                iconButton("Actions", icon: "ellipsis", id: "actionsDrawer") { openDrawer(.right) }
            }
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
        .foregroundStyle(Color(uiColor: Ink.text))
        .accessibilityLabel(name)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private func pageContent(_ page: Page) -> some View {
        switch page {
        case .library(let filter): libraryPage(filter)
        case .settings: NotebookSettings(store: store, close: dismissPage)
        case .source:
            MarkdownSourcePanel(source: note?.document.markdown ?? "") { draft in
                if let draft { editor.controller?.replaceSource(draft) }
                dismissPage()
            }
        }
    }

    private func libraryPage(_ filter: NoteFilter) -> some View {
        let items = store.data.matching(filter)
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                iconButton("Notebook", icon: "sidebar.left", id: "libraryNotebook") { openDrawer(.left) }
                Text(filter == .all ? "Note library" : filterTitle(filter))
                    .font(.custom("Baskerville-SemiBold", size: 24, relativeTo: .title2))
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                Button("Editor") { showEditor() }
                    .buttonStyle(RectangularButton())
                    .disabled(note == nil)
                    .accessibilityIdentifier("returnToEditor")
                iconButton("Settings", icon: "gearshape", id: "librarySettings") { showPage(.settings) }
            }
            .padding(.horizontal, 8)
            .overlay(alignment: .bottom) { Rule() }

            if filter == .trash {
                ActionRow("Empty Trash", destructive: true) {
                    confirmingDelete = .empty
                }
                .disabled(items.isEmpty)
            } else {
                ActionRow("New note", shortcut: NotebookCommand.newNote.shortcut) { newNote() }
                    .keyboardShortcut("n", modifiers: .command)
                    .accessibilityIdentifier("libraryNewNote")
            }

            if let libraryNaming { nameEditor(libraryNaming, close: { self.libraryNaming = nil }) }
            if items.isEmpty {
                Text(filter == .trash ? "Trash is empty." : "No notes")
                    .font(.subheadline).foregroundStyle(Color(uiColor: Ink.markup))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        if filter == .trash { trashRow(item) }
                        else { noteRow(item) }
                    }
                }
            }
            .accessibilityIdentifier("noteLibraryList")
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func trashConfirmation(_ request: TrashConfirmation) -> some View {
        ZStack {
            Color.black.opacity(0.24).ignoresSafeArea().accessibilityHidden(true)
                .onTapGesture { confirmingDelete = nil }
            menuCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text(request.title).font(.custom("Baskerville-SemiBold", size: 22, relativeTo: .title2))
                        .accessibilityAddTraits(.isHeader)
                    Text(request.message).font(.subheadline)
                        .foregroundStyle(Color(uiColor: Ink.markup))
                    HStack(spacing: 4) {
                        Spacer(minLength: 0)
                        Button("Cancel") { confirmingDelete = nil }
                            .accessibilityIdentifier("cancelTrashDeletion")
                        Button(request.action, role: .destructive) { deleteConfirmed(request) }
                            .accessibilityIdentifier("confirmTrashDeletion")
                    }
                    .buttonStyle(RectangularButton())
                }
                .padding(16)
            }
            .frame(maxWidth: 340)
            .padding(.horizontal, 16)
            .accessibilityElement(children: .contain)
        }
    }

    private func deleteConfirmed(_ request: TrashConfirmation) {
        confirmingDelete = nil
        switch request {
        case .note(let target):
            store.change { $0.permanentlyDelete(target.id) }
            editor.positions.removeValue(forKey: target.id)
        case .empty:
            for item in store.data.matching(.trash) { editor.positions.removeValue(forKey: item.id) }
            store.change { $0.emptyTrash() }
        }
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
                if side == .left && page == nil {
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
                    let y = min(max(top, row.midY), size.height - inset - min(submenuHeight(submenu), room))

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
        let shape = RoundedRectangle(cornerRadius: 3)
        return content()
            .background(Color(uiColor: Ink.surface))
            .clipShape(shape)
            .overlay { shape.strokeBorder(Color(uiColor: Ink.border)).allowsHitTesting(false) }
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
        FittingMenuRows(rows: rows)
    }

    private func menuHeader(_ title: String, back: Bool = false, close: @escaping () -> Void) -> some View {
        HStack(spacing: 0) {
            if back {
                iconButton("Back", icon: "chevron.left", id: "notebookBack", perform: close)
            }
            Text(title).font(.custom("GillSans-SemiBold", size: 17, relativeTo: .headline))
                .lineLimit(1).minimumScaleFactor(0.55)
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

    private func menuLink(_ title: String, to item: Submenu, shortcut: String? = nil, codeMark: Bool = false,
                          action: (() -> Void)? = nil) -> some View {
        ActionRow(title, shortcut: shortcut, trailing: drawer == .right ? "chevron.left" : "chevron.right",
                  codeMark: codeMark) {
            if let action { action() } else { openSubmenu(item) }
        }
        .background(submenuAnchor == item ? Color(uiColor: Ink.accent).opacity(0.08) : .clear)
        .anchorPreference(key: MenuAnchors.self, value: .bounds) { [item: $0] }
    }

    private var notebookRows: some View {
        VStack(spacing: 0) {
            ActionRow("New note", shortcut: page == nil && note != nil ? NotebookCommand.newNote.shortcut : nil) { newNote() }
            menuLink("Search", to: .notes(.search))
            ActionRow("All notes") { showPage(.library(.all)) }
            menuLink("Recent notes", to: .notes(.recent))
            menuLink("Pinned notes", to: .notes(.pinned))
            ActionRow("Trash") { showPage(.library(.trash)) }
            GroupLabel("Folders")
            menuLink("New folder", to: .name(.folder(nil))) {
                editName(.folder(nil), initial: "", fromRoot: true)
            }
            ForEach(store.data.folders.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { folder in
                menuLink(folder.name, to: .notes(.folder(folder.id)))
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
                        ActionRow("New note") { newNote(in: id) }
                            .accessibilityLabel("New note in folder")
                        ActionRow("Rename folder") { editName(.folder(id), initial: folder.name) }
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
                    ForEach(notes) { item in noteRow(item) }
                }
            }
        }
    }

    private func noteRow(_ item: SavedNote) -> some View {
        Button {
            let changingNote = note?.id != item.id
            if changingNote { rememberEditor() }
            store.change { $0.open(item.id) }
            if page != nil { showEditor(restorePosition: !changingNote) }
            else { closeDrawer(restore: !changingNote) }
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
                if item.id == note?.id { rememberEditor() }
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
                    showEditor(restorePosition: false)
                }
                .accessibilityIdentifier("restoreNote")
                Button("Delete permanently", role: .destructive) {
                    confirmingDelete = .note(item)
                }
                .accessibilityIdentifier("deleteTrashedNote")
            }
            .buttonStyle(RectangularButton())
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
        .overlay(alignment: .bottom) { Rule() }
    }

    private func noteSummary(_ item: SavedNote, selected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(item.title).font(.custom("Baskerville-SemiBold", size: 20, relativeTo: .body)).lineLimit(1)
                if item.pinned { Image(systemName: "pin.fill").font(.caption).foregroundStyle(Color(uiColor: Ink.accent)) }
                Spacer(minLength: 8)
                Text(item.modified, format: .dateTime.month(.abbreviated).day())
                    .font(.custom("Menlo-Regular", size: 12, relativeTo: .caption))
                    .fixedSize().foregroundStyle(Color(uiColor: Ink.markup))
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
                menuLink("Rename note", to: .name(.note(note.id))) {
                    editName(.note(note.id), initial: note.title, fromRoot: true)
                }
                menuLink("Find in note", to: .find, shortcut: NotebookCommand.find.shortcut)
                ActionRow(note.pinned ? "Unpin" : "Pin") {
                    store.edit(note.id) { $0.pinned.toggle() }
                }
                menuLink("Move to folder", to: .move)
                ActionRow("Duplicate note", shortcut: NotebookCommand.duplicate.shortcut) { duplicateNote() }
                menuLink("Note information", to: .info)

                GroupLabel("Content")
                menuLink("Code blocks", to: .code, codeMark: true)
                ActionRow("Markdown source") { showPage(.source) }
                ActionRow("Copy entire note") {
                    UIPasteboard.general.string = note.document.markdown
                    UIAccessibility.post(notification: .announcement, argument: "Note copied")
                    closeDrawer()
                }

                GroupLabel("Export")
                ShareLink(item: ExportMarkdown(text: note.document.markdown, name: note.title),
                          preview: SharePreview(note.title + ".md")) {
                    ActionLabel("Export Markdown")
                }.buttonStyle(.plain).accessibilityIdentifier("exportMarkdown")
                ShareLink(item: ExportPlainText(text: note.document.plainText, name: note.title),
                          preview: SharePreview(note.title + ".txt")) {
                    ActionLabel("Export plain text")
                }.buttonStyle(.plain)
                ShareLink(item: note.document.plainText) { ActionLabel("Share") }
                    .buttonStyle(.plain)
            }

            GroupLabel("Application")
            ActionRow("Settings", shortcut: note == nil ? nil : NotebookCommand.settings.shortcut) { showPage(.settings) }
            if let note {
                Spacer().frame(height: 8)
                ActionRow("Move to Trash", destructive: true) {
                    rememberEditor()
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
            nameEditor(naming, close: dismissSubmenu)
        case .move:
            VStack(spacing: 0) {
                menuHeader("Move to folder", back: true, close: dismissSubmenu)
                menuRows {
                    VStack(spacing: 0) {
                        ActionRow("No folder", trailing: note?.folderID == nil ? "checkmark" : nil) { move(to: nil) }
                        ForEach(store.data.folders) { folder in
                            ActionRow(folder.name, trailing: note?.folderID == folder.id ? "checkmark" : nil) {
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

    private func nameEditor(_ naming: Naming, close: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            menuHeader(naming.title, back: true, close: close)
            TextField("Name", text: $name)
                .accessibilityIdentifier("nameEntry")
                .textFieldStyle(.plain)
                .padding(12)
                .overlay(alignment: .bottom) { Rule() }
                .onSubmit { saveName(naming) }
            Button("Save") { saveName(naming) }
                .buttonStyle(RectangularButton())
                .frame(maxWidth: .infinity, minHeight: 44)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func submenuHeight(_ item: Submenu) -> CGFloat {
        switch item {
        case .name: return 136
        case .code, .find: return 300
        case .info: return 264
        case .move: return CGFloat(min(10, store.data.folders.count + 2)) * 44
        case .notes(let filter):
            let count = store.data.matching(filter, query: search).count
            let folderControls = if case .folder = filter { 112.0 } else { 0.0 }
            let searchField = filter == .search ? 46.0 : 0.0
            return min(420, 44 + folderControls + searchField + CGFloat(max(1, count)) * 72)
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
        if drawer == nil && page == nil { suspendEditor() }
        clearSubmenu()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { drawer = side }
    }

    private func closeDrawer(restore: Bool = true) {
        clearSubmenu()
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { drawer = nil }
        if restore && page == nil { resumeEditor() }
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
        if page == nil { rememberEditor() }
        store.change { $0.newNote(folderID: folder) }
        showEditor(restorePosition: false)
    }

    private func duplicateNote() {
        guard let note else { return }
        rememberEditor()
        store.change { $0.duplicate(note.id) }
        showEditor(restorePosition: false)
    }

    private func rememberEditor() {
        guard page == nil, let id = note?.id, let controller = editor.controller else { return }
        editor.positions[id] = controller.leaveNote()
    }

    private func showPage(_ destination: Page) {
        if page == nil { rememberEditor() }
        if destination == .settings { previousPage = page }
        else { previousPage = nil }
        libraryNaming = nil
        closeDrawer(restore: false)
        page = destination
    }

    private func showEditor(restorePosition: Bool = true) {
        closeDrawer(restore: false)
        libraryNaming = nil
        page = nil
        previousPage = nil
        guard restorePosition, let id = note?.id, let position = editor.positions[id] else { return }
        DispatchQueue.main.async {
            if page == nil && note?.id == id { editor.controller?.restorePosition(position) }
        }
    }

    private func dismissPage() {
        if let previousPage {
            self.previousPage = nil
            page = previousPage
        } else {
            showEditor()
        }
    }

    private func runCommand(_ command: NotebookCommand) {
        switch command {
        case .newNote: newNote()
        case .find:
            if drawer != .right { openDrawer(.right) }
            if submenu != .find { openSubmenu(.find) }
        case .duplicate: duplicateNote()
        case .settings: showPage(.settings)
        default: break
        }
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
        if drawer == nil, case .library = page {
            libraryNaming = target
        } else if fromRoot {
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
            if libraryNaming != nil { libraryNaming = nil }
            else { dismissSubmenu() }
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
            HStack(spacing: 8) {
                Button("Cancel") { finish(nil) }
                    .buttonStyle(RectangularButton())
                    .fixedSize(horizontal: true, vertical: false)
                Text("Markdown source").font(.custom("Baskerville-SemiBold", size: 22, relativeTo: .title2))
                    .lineLimit(1).minimumScaleFactor(0.55)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(.isHeader)
                Button("Save") { finish(draft) }
                    .buttonStyle(RectangularButton())
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityIdentifier("saveMarkdownSource")
            }
            .padding(.horizontal, 12)
            Rule()
            SourceTextView(text: $draft)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        view.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: Ink.mono(size: 16))
        view.dataDetectorTypes = []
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
            .padding(.leading, 12).padding(.top, 6).padding(.bottom, 3)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct FittingMenuRows<Rows: View>: View {
    let rows: Rows

    init(@ViewBuilder rows: () -> Rows) { self.rows = rows() }

    var body: some View {
        ViewThatFits(in: .vertical) {
            rows.fixedSize(horizontal: false, vertical: true)
            ScrollView { rows }.scrollDismissesKeyboard(.interactively)
        }
    }
}

struct RectangularButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.custom("GillSans", size: 17, relativeTo: .subheadline))
            .lineLimit(1).minimumScaleFactor(0.55)
            .padding(.horizontal, 8)
            .frame(minWidth: 44, minHeight: 44)
            .foregroundStyle(Color(uiColor: configuration.role == .destructive ? Ink.destructive : Ink.text))
            .background(configuration.isPressed ? Color(uiColor: Ink.border) : .clear, in: RoundedRectangle(cornerRadius: 3))
            .opacity(enabled ? 1 : 0.45)
            .contentShape(Rectangle())
    }
}

struct ActionLabel: View {
    let title: String
    var shortcut: String?
    var trailing: String?
    var codeMark = false
    var destructive = false

    init(_ title: String, shortcut: String? = nil, trailing: String? = nil, codeMark: Bool = false,
         destructive: Bool = false) {
        self.title = title
        self.shortcut = shortcut
        self.trailing = trailing
        self.codeMark = codeMark
        self.destructive = destructive
    }

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.custom("GillSans", size: 17, relativeTo: .subheadline))
                .lineLimit(1).minimumScaleFactor(0.55)
                .layoutPriority(1)
            Spacer(minLength: 4)
            if let keys = codeMark ? "```" : shortcut {
                Text(verbatim: keys)
                    .font(.custom("Menlo-Regular", size: codeMark ? 17 : 13, relativeTo: .caption))
                    .fixedSize()
                    .foregroundStyle(Color(uiColor: Ink.markup))
                    .accessibilityHidden(true)
            }
            if let trailing {
                Image(systemName: trailing).font(.caption2.weight(.semibold))
                    .foregroundStyle(Color(uiColor: Ink.markup))
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(Color(uiColor: destructive ? Ink.destructive : Ink.text))
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.horizontal, 12)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) { Rule().padding(.horizontal, 12) }
    }
}

struct ActionRow: View {
    let title: String
    let shortcut: String?
    let trailing: String?
    let codeMark: Bool
    let destructive: Bool
    let action: () -> Void

    init(_ title: String, shortcut: String? = nil, trailing: String? = nil, codeMark: Bool = false, destructive: Bool = false,
         action: @escaping () -> Void) {
        self.title = title
        self.shortcut = shortcut
        self.trailing = trailing
        self.codeMark = codeMark
        self.destructive = destructive
        self.action = action
    }

    var body: some View {
        Button(role: destructive ? .destructive : nil, action: action) {
            ActionLabel(title, shortcut: shortcut, trailing: trailing, codeMark: codeMark, destructive: destructive)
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
                Text(title).font(.custom("Baskerville-SemiBold", size: 24, relativeTo: .title2))
                    .lineLimit(1).minimumScaleFactor(0.55).accessibilityAddTraits(.isHeader)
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
        FittingMenuRows {
            VStack(spacing: 0) {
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
                                        .font(.custom("Menlo-Regular", size: 13, relativeTo: .footnote))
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
        }.frame(maxWidth: .infinity, alignment: .topLeading)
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
                .background(Color(uiColor: Ink.paper), in: RoundedRectangle(cornerRadius: 3))
                .padding(12)
            Rule()
            FittingMenuRows {
                VStack(spacing: 0) {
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
        }
    }
}
