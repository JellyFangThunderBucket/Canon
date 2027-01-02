import SwiftUI
import UIKit

@MainActor
struct Notebook: View {
    private enum Page: Equatable { case library, settings, source, vats }

    private enum Panel: Equatable {
        case browse, actions, find, outline, share, move, details, name(Naming)

        var title: String {
            switch self {
            case .browse: "Browse"
            case .actions: "Note actions"
            case .find: "Find in note"
            case .outline: "On this page"
            case .share: "Share & export"
            case .move: "Move to folder"
            case .details: "Note details"
            case .name(let naming): naming.title
            }
        }
    }

    private enum Naming: Equatable {
        case note(UUID), folder(UUID?)

        var title: String {
            switch self {
            case .note: "Rename note"
            case .folder(let id): id == nil ? "New folder" : "Rename folder"
            }
        }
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

    @StateObject private var store = NotebookStore()
    @StateObject private var editor = EditorLink()
    @AppStorage("kanon.writingVat") private var writingVat = WritingVat.paper
    @AppStorage("kanon.vatDepth") private var vatDepth = 0.0
    @AppStorage("kanon.vatMotion") private var vatMotion = true
    @State private var page: Page?
    @State private var previousPage: Page?
    @State private var filter = NoteFilter.all
    @State private var search = ""
    @FocusState private var librarySearchFocused: Bool
    @State private var panel: Panel = .actions
    @State private var panelRoot: Panel = .actions
    @State private var panelPresented = false
    @State private var restoreAfterPanel = true
    @State private var afterPanel: (() -> Void)?
    @State private var name = ""
    @State private var confirmingDelete: TrashConfirmation?
    @State private var undoDeletion: (() -> Void)?
    @State private var undoNoticeID: UUID?

    private var note: SavedNote? { store.data.current }
    private var colorScheme: ColorScheme? {
        switch store.data.settings.appearance {
        case .light: .light
        case .dark: .dark
        case .system: nil
        }
    }

    var body: some View {
        ZStack {
            editorPage
                .opacity(page == nil ? 1 : 0)
                .accessibilityHidden(page != nil || panelPresented)
                .allowsHitTesting(page == nil && !panelPresented)
                .ignoresSafeArea(.keyboard, edges: .bottom)

            if let page {
                pageContent(page)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(Color(uiColor: Ink.paper))
                    .accessibilityHidden(panelPresented || confirmingDelete != nil)
                    .allowsHitTesting(!panelPresented && confirmingDelete == nil)
            }
            if let confirmingDelete { trashConfirmation(confirmingDelete) }
        }
        .overlay(alignment: .bottom) {
            if page == nil && !panelPresented { undoNotice }
        }
        .background(Color(uiColor: Ink.paper).ignoresSafeArea())
        .foregroundStyle(Color(uiColor: Ink.text))
        .tint(Color(uiColor: Ink.accent))
        .preferredColorScheme(colorScheme)
        .sheet(isPresented: $panelPresented, onDismiss: didDismissPanel) {
            panelSheet
                .presentationDragIndicator(.visible)
                .presentationBackground(Color(uiColor: Ink.surface))
                .foregroundStyle(Color(uiColor: Ink.text))
                .tint(Color(uiColor: Ink.accent))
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
                NotebookSurface(note: note, settings: store.data.settings,
                                isEditorVisible: page == nil && !panelPresented,
                                showsVat: writingVat != .paper, link: editor,
                                onChange: { document in
                                    dismissUndoNotice()
                                    store.edit(note.id) { $0.document = document }
                                },
                                onDeletion: { action in showUndoNotice(action) }, onCommand: runCommand)
                    .id(note.id)
            } else {
                ContentUnavailableView("No open note", systemImage: "note.text")
                    .frame(maxHeight: .infinity)
            }
        }
        .background {
            if page == nil && writingVat != .paper {
                let paper = Color(uiColor: Ink.paper)
                VatCurrent(vat: writingVat, depth: WritingVat.normalizedDepth(vatDepth),
                           moving: vatMotion && !panelPresented)
                    .overlay {
                        LinearGradient(
                            stops: [
                                .init(color: paper.opacity(0.32), location: 0),
                                .init(color: paper.opacity(0.80), location: 0.07),
                                .init(color: paper.opacity(0.80), location: 0.93),
                                .init(color: paper.opacity(0.32), location: 1)
                            ],
                            startPoint: .leading, endPoint: .trailing
                        )
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    private var navigation: some View {
        ZStack {
            if let title = note?.title, title != "Untitled" {
                Text(title).font(.headline)
                    .lineLimit(1).padding(.horizontal, 106)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("currentNoteTitle")
            } else {
                wordmark.accessibilityIdentifier("currentNoteTitle")
            }

            HStack(spacing: 0) {
                Button { showPage(.library) } label: {
                    Label("Notes", systemImage: "chevron.left")
                }
                .buttonStyle(RectangularButton())
                .accessibilityIdentifier("noteLibrary")
                Spacer(minLength: 0)
                iconButton("Writing vats", icon: "water.waves", id: "writingVats") { showPage(.vats) }
                    .foregroundStyle(Color(uiColor: writingVat == .paper ? Ink.text : Ink.accent))
                    .accessibilityValue(writingVat.title)
                if note != nil {
                    iconButton("Note actions", icon: "ellipsis", id: "actionsDrawer") { openPanel(.actions) }
                }
            }
        }
        .padding(.horizontal, 14)
        .overlay(alignment: .bottom) { Rule() }
    }

    private var wordmark: some View {
        Text("kanōn.").font(.custom("Baskerville-SemiBold", size: 22, relativeTo: .headline))
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }

    private func iconButton(_ title: String, icon: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private func pageContent(_ page: Page) -> some View {
        switch page {
        case .library: libraryPage
        case .settings: NotebookSettings(store: store, close: dismissPage)
        case .vats:
            VatExplorer(selected: writingVat, moving: $vatMotion, write: { vat, depth in
                writingVat = vat
                vatDepth = depth
                if note == nil && vat != .paper { newNote() }
                else { dismissPage() }
            }, close: dismissPage)
        case .source:
            MarkdownSourcePanel(source: note?.document.markdown ?? "") { draft in
                if let draft { editor.controller?.replaceSource(draft) }
                dismissPage()
            }
        }
    }

    private var libraryPage: some View {
        let notes = store.data.matching(filter, query: search)
        return VStack(spacing: 0) {
            libraryHeader
            Rule()
            ScrollView {
                LazyVStack(spacing: 0) {
                    if notes.isEmpty {
                        libraryEmptyState
                    } else {
                        ForEach(notes) { item in
                            if filter == .trash { trashRow(item) }
                            else { noteRow(item) }
                        }
                    }
                }
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("noteLibraryList")
            .scrollDismissesKeyboard(.interactively)
            .defaultScrollAnchor(.top)
            .id(filter)
        }
    }

    private var libraryHeader: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 4) {
                wordmark.padding(.leading, 4)
                Spacer()
                iconButton("Settings", icon: "gearshape", id: "librarySettings") { showPage(.settings) }
                if note != nil {
                    iconButton("Return to editor", icon: "xmark", id: "returnToEditor") { showEditor() }
                }
            }
            HStack {
                Text("Notes")
                    .font(.largeTitle.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button {
                    if case .folder(let id) = filter { newNote(in: id) }
                    else { newNote() }
                } label: {
                    Label("New note", systemImage: "square.and.pencil")
                }
                .buttonStyle(RectangularButton(emphasized: true))
                .accessibilityIdentifier("libraryNewNote")
                .keyboardShortcut("n", modifiers: .command)
            }
            .padding(.horizontal, 4)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").accessibilityHidden(true)
                TextField("Search notes", text: $search)
                    .accessibilityIdentifier("searchNotes")
                    .focused($librarySearchFocused)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .foregroundStyle(Color(uiColor: Ink.text))
                if !search.isEmpty {
                    iconButton("Clear search", icon: "xmark.circle.fill", id: "clearLibrarySearch") { search = "" }
                }
            }
            .foregroundStyle(Color(uiColor: Ink.markup))
            .frame(minHeight: 44)
            .padding(.horizontal, 12)
            .background(Color(uiColor: Ink.surface), in: RoundedRectangle(cornerRadius: 9))

            HStack {
                Button {
                    openPanel(.browse)
                } label: {
                    HStack(spacing: 7) {
                        Text(filterTitle(filter)).fontWeight(.medium)
                        Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).accessibilityHidden(true)
                    }
                }
                .buttonStyle(RectangularButton())
                .accessibilityHint("Choose which notes to show")
                .accessibilityIdentifier("browseNotes")
                Spacer(minLength: 4)
                if filter == .trash {
                    Button("Empty Trash", role: .destructive) { confirmingDelete = .empty }
                        .buttonStyle(RectangularButton())
                        .disabled(store.data.matching(.trash).isEmpty)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 3)
        .frame(maxWidth: 680)
        .frame(maxWidth: .infinity)
    }

    private var libraryEmptyState: some View {
        Text(!search.isEmpty ? "No matching notes" : (filter == .trash ? "Trash is empty." : "No notes here yet."))
            .font(.subheadline)
            .foregroundStyle(Color(uiColor: Ink.markup))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 24)
    }

    private func noteRow(_ item: SavedNote) -> some View {
        Button {
            let changingNote = note?.id != item.id
            store.change { $0.open(item.id) }
            showEditor(restorePosition: !changingNote)
        } label: {
            noteSummary(item, selected: item.id == note?.id)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("noteRow-\(item.title)")
        .overlay(alignment: .bottom) { Rule().padding(.horizontal, 20) }
    }

    private func trashRow(_ item: SavedNote) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            noteSummary(item, selected: false)
            HStack(spacing: 8) {
                Button("Restore") {
                    store.change { $0.restore(item.id) }
                    showEditor(restorePosition: false)
                }
                .accessibilityIdentifier("restoreNote")
                Button("Delete permanently", role: .destructive) { confirmingDelete = .note(item) }
                    .accessibilityIdentifier("deleteTrashedNote")
            }
            .buttonStyle(RectangularButton())
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
        }
        .overlay(alignment: .bottom) { Rule().padding(.horizontal, 20) }
    }

    private func noteSummary(_ item: SavedNote, selected: Bool) -> some View {
        let preview = item.preview
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                if item.pinned && item.trashed == nil {
                    Image(systemName: "pin.fill").font(.caption)
                        .foregroundStyle(Color(uiColor: Ink.accent))
                        .accessibilityLabel("Pinned")
                }
                Text(item.title).font(.headline).lineLimit(1)
                Spacer(minLength: 0)
                Text(item.modified, format: .dateTime.month(.abbreviated).day())
                    .font(.caption.monospacedDigit())
                    .fixedSize()
                    .foregroundStyle(Color(uiColor: Ink.markup))
            }
            Text(verbatim: preview.isEmpty ? " " : preview)
                .font(.subheadline)
                .lineLimit(2, reservesSpace: true)
                .foregroundStyle(Color(uiColor: Ink.markup))
                .accessibilityHidden(preview.isEmpty)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .background(selected ? Color(uiColor: Ink.accent).opacity(0.055) : .clear)
        .contentShape(Rectangle())
    }

    private var panelSheet: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                if panel != panelRoot {
                    iconButton("Back", icon: "chevron.left", id: "panelBack") { panel = panelRoot }
                }
                Text(panel.title).font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.leading, panel == panelRoot ? 4 : 0)
                Spacer(minLength: 0)
                Button("Done") { closePanel() }
                    .buttonStyle(RectangularButton())
                    .accessibilityIdentifier("closeActionsPanel")
            }
            .padding(.top, 15)
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
            panelBody
        }
        .background(Color(uiColor: Ink.surface).ignoresSafeArea())
    }

    @ViewBuilder private var panelBody: some View {
        if panel == .find {
            FindInNote(document: note?.document ?? MarkdownNote("")) { id, range in
                jump(id, selection: range)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        } else {
            ScrollView {
                VStack(spacing: 14) {
                    switch panel {
                    case .browse: browseRows
                    case .actions: actionsRows
                    case .outline: outlineRows
                    case .share: shareRows
                    case .move: moveRows
                    case .details: detailsRows
                    case .name(let naming): nameEditor(naming)
                    case .find: EmptyView()
                    }
                }
                .frame(maxWidth: 560)
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
            .id(panel.title)
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private var browseRows: some View {
        Group {
            rowGroup {
                browseRow(.all, icon: "note.text")
                browseRow(.recent, icon: "clock")
                browseRow(.pinned, icon: "pin")
                browseRow(.trash, icon: "trash")
            }
            VStack(spacing: 6) {
                GroupLabel("Folders")
                rowGroup {
                    let folders = store.data.folders.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                    ForEach(folders) { folder in browseRow(.folder(folder.id), icon: "folder") }
                    ActionRow("New folder", symbol: "folder.badge.plus") {
                        editName(.folder(nil), initial: "")
                    }
                    if case .folder(let id) = filter, let folder = folders.first(where: { $0.id == id }) {
                        ActionRow("Rename folder", symbol: "pencil") {
                            editName(.folder(id), initial: folder.name)
                        }
                    }
                }
            }
        }
    }

    private func browseRow(_ destination: NoteFilter, icon: String) -> some View {
        ActionRow(filterTitle(destination), symbol: icon, trailing: filter == destination ? "checkmark" : nil) {
            filter = destination
            search = ""
            closePanel(restore: false)
        }
        .accessibilityAddTraits(filter == destination ? .isSelected : [])
    }

    @ViewBuilder private var actionsRows: some View {
        if let note {
            rowGroup {
                ActionRow("Find in note", symbol: "magnifyingglass", shortcut: NotebookCommand.find.shortcut,
                          trailing: "chevron.right") { panel = .find }
                ActionRow("On this page", symbol: "list.bullet.indent", trailing: "chevron.right") { panel = .outline }
            }
            rowGroup {
                ActionRow("Rename note", symbol: "pencil") { editName(.note(note.id), initial: note.title) }
                ActionRow(note.pinned ? "Unpin" : "Pin", symbol: note.pinned ? "pin.slash" : "pin") {
                    store.edit(note.id) { $0.pinned.toggle() }
                    closePanel()
                }
                ActionRow("Move to folder", symbol: "folder", trailing: "chevron.right") { panel = .move }
                ActionRow("Duplicate note", symbol: "plus.square.on.square", shortcut: NotebookCommand.duplicate.shortcut) {
                    closePanel(restore: false) { duplicateNote() }
                }
            }
            rowGroup {
                ActionRow("Share & export", symbol: "square.and.arrow.up", trailing: "chevron.right") { panel = .share }
                ActionRow("Markdown source", symbol: "doc.plaintext") {
                    closePanel(restore: false) { showPage(.source) }
                }
                ActionRow("Note details", symbol: "info.circle", trailing: "chevron.right") { panel = .details }
            }
            rowGroup {
                ActionRow("Move to Trash", symbol: "trash", destructive: true) {
                    rememberEditor()
                    closePanel(restore: false) { store.change { $0.trash(note.id) } }
                }
            }
        }
    }

    @ViewBuilder private var outlineRows: some View {
        if let document = note?.document {
            let headings = document.headings
            if !headings.isEmpty {
                VStack(spacing: 6) {
                    GroupLabel("Headings")
                    rowGroup {
                        ForEach(headings) { entry in
                            Button { jump(entry.block, selection: entry.range, editing: false) } label: {
                                Text(entry.title)
                                    .font(entry.level == 1 ? .body.weight(.semibold) : .body)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .padding(.leading, CGFloat(entry.level - 1) * 12 + 14)
                                    .padding(.trailing, 14)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("outlineHeading")
                            .overlay(alignment: .bottom) { Rule().padding(.horizontal, 14) }
                        }
                    }
                }
            }
            let hasCode = document.blocks.contains { if case .code = $0.content { return true }; return false }
            if hasCode {
                VStack(spacing: 6) {
                    GroupLabel("Code blocks")
                    rowGroup { CodeIndex(document: document) { jump($0) } }
                }
            } else if headings.isEmpty {
                Text("Headings and code blocks will appear here.")
                    .font(.subheadline)
                    .foregroundStyle(Color(uiColor: Ink.markup))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
        }
    }

    @ViewBuilder private var shareRows: some View {
        if let note {
            rowGroup {
                ShareLink(item: note.document.plainText) {
                    ActionLabel("Share plain text", symbol: "square.and.arrow.up")
                }.buttonStyle(.plain)
                ShareLink(item: ExportMarkdown(text: note.document.markdown, name: note.title),
                          preview: SharePreview(note.title + ".md")) {
                    ActionLabel("Export Markdown", symbol: "doc")
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("exportMarkdown")
                ShareLink(item: ExportPlainText(text: note.document.plainText, name: note.title),
                          preview: SharePreview(note.title + ".txt")) {
                    ActionLabel("Export plain text", symbol: "doc")
                }.buttonStyle(.plain)
                ActionRow("Copy entire note", symbol: "doc.on.doc") {
                    UIPasteboard.general.string = note.document.markdown
                    UIAccessibility.post(notification: .announcement, argument: "Note copied")
                    closePanel()
                }
            }
        }
    }

    private var moveRows: some View {
        rowGroup {
            ActionRow("No folder", symbol: "note.text", trailing: note?.folderID == nil ? "checkmark" : nil) {
                move(to: nil)
            }
            ForEach(store.data.folders.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { folder in
                ActionRow(folder.name, symbol: "folder", trailing: note?.folderID == folder.id ? "checkmark" : nil) {
                    move(to: folder.id)
                }
            }
        }
    }

    @ViewBuilder private var detailsRows: some View {
        if let note {
            rowGroup {
                InfoRow("Title", note.title)
                InfoRow("Created", note.created.formatted(date: .abbreviated, time: .shortened))
                InfoRow("Modified", note.modified.formatted(date: .abbreviated, time: .shortened))
                InfoRow("Folder", store.data.folders.first { $0.id == note.folderID }?.name ?? "No folder")
                InfoRow("Words", String(note.document.plainText.split(whereSeparator: \.isWhitespace).count))
            }
        }
    }

    private func nameEditor(_ naming: Naming) -> some View {
        rowGroup {
            TextField("Name", text: $name)
                .accessibilityIdentifier("nameEntry")
                .submitLabel(.done)
                .frame(minHeight: 48)
                .padding(.horizontal, 14)
                .onSubmit { saveName(naming) }
            Rule().padding(.horizontal, 14)
            Button("Save") { saveName(naming) }
                .buttonStyle(RectangularButton())
                .frame(maxWidth: .infinity)
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func rowGroup<Rows: View>(@ViewBuilder _ rows: () -> Rows) -> some View {
        VStack(spacing: 0, content: rows)
            .background(Color(uiColor: Ink.paper), in: RoundedRectangle(cornerRadius: 11))
            .clipShape(RoundedRectangle(cornerRadius: 11))
    }

    private func filterTitle(_ filter: NoteFilter) -> String {
        switch filter {
        case .all, .search: "All notes"
        case .recent: "Recently opened"
        case .pinned: "Pinned"
        case .trash: "Trash"
        case .folder(let id): store.data.folders.first { $0.id == id }?.name ?? "Folder"
        }
    }

    private func openPanel(_ destination: Panel) {
        guard !panelPresented else { return }
        librarySearchFocused = false
        if page == nil, let id = note?.id, let bookmark = editor.controller?.suspendEditing() {
            editor.suspended = (id, bookmark)
        }
        panelRoot = destination
        panel = destination
        restoreAfterPanel = true
        afterPanel = nil
        panelPresented = true
    }

    private func closePanel(restore: Bool = true, then: (() -> Void)? = nil) {
        restoreAfterPanel = restore
        afterPanel = then
        panelPresented = false
    }

    private func didDismissPanel() {
        let saved = editor.suspended
        editor.suspended = nil
        let next = afterPanel
        afterPanel = nil
        if restoreAfterPanel, let saved, saved.note == note?.id, page == nil {
            editor.controller?.restoreEditing(saved.position)
        }
        next?()
    }

    private func rememberEditor() {
        guard page == nil, let id = note?.id, let controller = editor.controller else { return }
        editor.positions[id] = controller.leaveNote()
    }

    private func showPage(_ destination: Page) {
        librarySearchFocused = false
        if page == nil { rememberEditor() }
        previousPage = destination == .settings ? page : nil
        page = destination
    }

    private func showEditor(restorePosition: Bool = true) {
        librarySearchFocused = false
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

    private func newNote(in folder: UUID? = nil) {
        rememberEditor()
        store.change { $0.newNote(folderID: folder) }
        showEditor(restorePosition: false)
    }

    private func duplicateNote() {
        guard let note else { return }
        rememberEditor()
        store.change { $0.duplicate(note.id) }
        showEditor(restorePosition: false)
    }

    private func runCommand(_ command: NotebookCommand) {
        switch command {
        case .newNote: newNote()
        case .find: openPanel(.find)
        case .actions: openPanel(.actions)
        case .duplicate: duplicateNote()
        case .settings: showPage(.settings)
        default: break
        }
    }

    private func jump(_ block: UUID, selection: NSRange? = nil, editing: Bool = true) {
        closePanel(restore: false) { editor.controller?.reveal(block, selection: selection, editing: editing) }
    }

    private func move(to folder: UUID?) {
        if let id = note?.id { store.edit(id) { $0.folderID = folder } }
        closePanel()
    }

    private func editName(_ naming: Naming, initial: String) {
        name = initial
        panel = .name(naming)
    }

    private func saveName(_ naming: Naming) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        switch naming {
        case .note(let id):
            store.edit(id) { $0.title = trimmed }
            closePanel()
        case .folder(let id):
            if let id {
                store.change { data in
                    if let index = data.folders.firstIndex(where: { $0.id == id }) {
                        data.folders[index].name = trimmed
                    }
                }
            } else {
                let folder = NoteFolder(name: trimmed)
                store.change { $0.folders.append(folder) }
                filter = .folder(folder.id)
                search = ""
            }
            closePanel(restore: false)
        }
    }

    private func trashConfirmation(_ request: TrashConfirmation) -> some View {
        ZStack {
            Color.black.opacity(0.24).ignoresSafeArea().accessibilityHidden(true)
                .onTapGesture { confirmingDelete = nil }
            VStack(alignment: .leading, spacing: 12) {
                Text(request.title).font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(request.message).font(.subheadline).foregroundStyle(Color(uiColor: Ink.markup))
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
            .background(Color(uiColor: Ink.paper), in: RoundedRectangle(cornerRadius: 11))
            .frame(maxWidth: 350)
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

    @ViewBuilder private var undoNotice: some View {
        if let undoDeletion, let notice = undoNoticeID {
            HStack {
                Text("Code block deleted").font(.footnote)
                Spacer()
                Button("Undo") { dismissUndoNotice(); undoDeletion() }.buttonStyle(RectangularButton())
                iconButton("Dismiss undo notice", icon: "xmark", id: "dismissUndoNotice") { dismissUndoNotice() }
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
                Text("Markdown source").font(.headline)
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
        Text(title).font(.footnote.weight(.medium))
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
    var emphasized = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(emphasized ? .semibold : .medium))
            .lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, emphasized ? 12 : 8)
            .frame(minWidth: 44, minHeight: 44)
            .foregroundStyle(Color(uiColor: configuration.role == .destructive ? Ink.destructive : (emphasized ? Ink.accent : Ink.text)))
            .background(configuration.isPressed ? Color(uiColor: Ink.border) : (emphasized ? Color(uiColor: Ink.accent).opacity(0.09) : .clear),
                        in: RoundedRectangle(cornerRadius: 8))
            .opacity(enabled ? 1 : 0.45)
            .contentShape(Rectangle())
    }
}

struct ActionLabel: View {
    let title: String
    var symbol: String?
    var shortcut: String?
    var trailing: String?
    var destructive = false

    init(_ title: String, symbol: String? = nil, shortcut: String? = nil, trailing: String? = nil,
         destructive: Bool = false) {
        self.title = title
        self.symbol = symbol
        self.shortcut = shortcut
        self.trailing = trailing
        self.destructive = destructive
    }

    var body: some View {
        HStack(spacing: 10) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 16)).frame(width: 22)
                    .foregroundStyle(Color(uiColor: destructive ? Ink.destructive : Ink.markup))
                    .accessibilityHidden(true)
            }
            Text(title).font(.body)
                .lineLimit(1).minimumScaleFactor(0.6)
                .layoutPriority(1)
            Spacer(minLength: 4)
            if let keys = shortcut {
                Text(verbatim: keys)
                    .font(.system(.caption, design: .monospaced))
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
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .padding(.horizontal, 14)
        .contentShape(Rectangle())
        .overlay(alignment: .bottom) { Rule().padding(.leading, symbol == nil ? 14 : 46) }
    }
}

struct ActionRow: View {
    let title: String
    let symbol: String?
    let shortcut: String?
    let trailing: String?
    let destructive: Bool
    let action: () -> Void

    init(_ title: String, symbol: String? = nil, shortcut: String? = nil, trailing: String? = nil, destructive: Bool = false,
         action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.shortcut = shortcut
        self.trailing = trailing
        self.destructive = destructive
        self.action = action
    }

    var body: some View {
        Button(role: destructive ? .destructive : nil, action: action) {
            ActionLabel(title, symbol: symbol, shortcut: shortcut, trailing: trailing, destructive: destructive)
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
                Text(title).font(.title3.weight(.semibold))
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
        VStack(spacing: 0) {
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
        .frame(maxWidth: .infinity, alignment: .topLeading)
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
