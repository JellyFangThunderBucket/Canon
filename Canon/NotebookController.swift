import UIKit
import UniformTypeIdentifiers

private final class WritingView: UITextView {
    let blockID: UUID
    let isCode: Bool
    var projection: ProseMarkup?
    var pendingStyles: Set<NoteFormatting>?
    var pendingCaret: Int?
    var committedDisplay: String?
    var removeWhenEmpty: (() -> Bool)?
    var formatFromKeyboard: ((NoteFormatting) -> Void)?
    var settings: EditorSettings
    var widthChanged: (() -> Void)?
    private var previousWidth: CGFloat = 0

    init(id: UUID, isCode: Bool, settings: EditorSettings) {
        self.blockID = id
        self.isCode = isCode
        self.settings = settings
        super.init(frame: .zero, textContainer: nil)
        // Explicitly use TextKit 1 for unwrapped lines and line-fragment measurement.
        _ = layoutManager
        backgroundColor = .clear
        tintColor = Ink.accent
        textColor = Ink.text
        font = isCode ? Ink.code(settings) : Ink.body(settings)
        translatesAutoresizingMaskIntoConstraints = false
        textContainer.lineFragmentPadding = 0
        textContainerInset = isCode ? UIEdgeInsets(top: 5, left: 14, bottom: 10, right: 14)
                                    : UIEdgeInsets(top: 3, left: 0, bottom: 3, right: 0)
        isScrollEnabled = false
        dataDetectorTypes = []
        alwaysBounceVertical = false
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        isDirectionalLockEnabled = true
        contentInsetAdjustmentBehavior = .never
        keyboardDismissMode = .none
        accessibilityIdentifier = isCode ? "codeEditor" : "proseEditor"
        accessibilityLabel = isCode ? "Code" : "Note text"
        configure(settings)
    }

    func configure(_ settings: EditorSettings) {
        self.settings = settings
        if isCode {
            disableSmartInput()
            textContainer.widthTracksTextView = true
            textContainer.heightTracksTextView = false
            textContainer.size.height = CGFloat.greatestFiniteMagnitude
            textContainer.lineBreakMode = settings.wrapCode ? .byCharWrapping : .byWordWrapping
        } else {
            autocorrectionType = settings.correction ? .yes : .no
            spellCheckingType = settings.spelling ? .yes : .no
            autocapitalizationType = settings.capitalization ? .sentences : .none
        }
    }

    override var keyCommands: [UIKeyCommand]? {
        let systemCommands = super.keyCommands ?? []
        guard !isCode else { return systemCommands }
        let formats = NotebookCommand.allCases.filter { $0.formatting != nil }
        let shortcuts = formats.compactMap { command -> UIKeyCommand? in
            guard let input = command.input else { return nil }
            let shortcut = UIKeyCommand(input: input, modifierFlags: command.modifiers,
                                        action: #selector(applyKeyboardFormat(_:)))
            shortcut.discoverabilityTitle = command.title
            shortcut.wantsPriorityOverSystemBehavior = true
            return shortcut
        }
        return shortcuts + systemCommands.filter { systemCommand in
            !shortcuts.contains { $0.input == systemCommand.input && $0.modifierFlags == systemCommand.modifierFlags }
        }
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(applyKeyboardFormat(_:)) {
            return !isCode && isFirstResponder && markedTextRange == nil
        }
        return super.canPerformAction(action, withSender: sender)
    }

    @objc private func applyKeyboardFormat(_ shortcut: UIKeyCommand) {
        guard !isCode, markedTextRange == nil, let format = NotebookCommand.allCases.first(where: {
            $0.input == shortcut.input && $0.modifiers == shortcut.modifierFlags
        })?.formatting else { return }
        formatFromKeyboard?(format)
    }

    override func paste(_ sender: Any?) {
        guard !isCode, let rich = UIPasteboard.general.data(forPasteboardType: UTType.rtf.identifier),
              let attributed = try? NSAttributedString(data: rich, options: [.documentType: NSAttributedString.DocumentType.rtf],
                                                       documentAttributes: nil),
              !attributed.string.contains("\u{FFFC}") else { super.paste(sender); return }
        var runs: [(String, Set<NoteFormatting>)] = []
        attributed.enumerateAttributes(in: NSRange(location: 0, length: attributed.length)) { attributes, range, _ in
            let font = attributes[.font] as? UIFont
            let traits = font?.fontDescriptor.symbolicTraits ?? []
            var styles: Set<NoteFormatting> = []
            if traits.contains(.traitBold) { styles.insert(.bold) }
            if traits.contains(.traitItalic) { styles.insert(.italic) }
            if ((attributes[.underlineStyle] as? NSNumber)?.intValue ?? 0) != 0 { styles.insert(.underline) }
            if ((attributes[.strikethroughStyle] as? NSNumber)?.intValue ?? 0) != 0 { styles.insert(.strikethrough) }
            if traits.contains(.traitMonoSpace) { styles.insert(.inlineCode) }
            runs.append(((attributed.string as NSString).substring(with: range), styles))
        }
        guard runs.contains(where: { !$0.1.isEmpty }) else { super.paste(sender); return }
        insertText(ProseMarkup.markdownForPaste(runs))
    }

    override func deleteBackward() {
        if isCode && (text ?? "").isEmpty && removeWhenEmpty?() == true { return }
        super.deleteBackward()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func disableSmartInput() {
        autocorrectionType = .no
        spellCheckingType = .no
        autocapitalizationType = .none
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width != previousWidth {
            previousWidth = bounds.width
            widthChanged?()
        }
    }

    func requiredCodeWidth() -> CGFloat {
        guard !settings.wrapCode else { return 0 }
        let attributes: [NSAttributedString.Key: Any] = [.font: Ink.code(settings)]
        let widest = (text ?? "").split(whereSeparator: \.isNewline).map { line in
            let measured = line.replacingOccurrences(of: "\t", with: "    ") as NSString
            return measured.size(withAttributes: attributes).width
        }.max() ?? 0
        return ceil(widest) + textContainerInset.left + textContainerInset.right + 2
    }

    func measuredHeight() -> CGFloat {
        if !isCode {
            return max(ceil(Ink.body(settings).lineHeight) + 6,
                       ceil(sizeThatFits(CGSize(width: max(1, bounds.width), height: CGFloat.greatestFiniteMagnitude)).height))
        }
        let width = max(1, bounds.width - textContainerInset.left - textContainerInset.right)
        // Measure all line fragments independently of the scroll view's previous viewport height.
        let container = NSTextContainer(size: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.lineBreakMode = textContainer.lineBreakMode
        let layout = NSLayoutManager()
        let storage = NSTextStorage(attributedString: attributedText ?? NSAttributedString(string: ""))
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        layout.ensureLayout(for: container)
        let lastLine = max(layout.usedRect(for: container).maxY, layout.extraLineFragmentRect.maxY)
        let lineCount = (text ?? "").split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).count
        let minimum = CGFloat(max(1, lineCount)) * Ink.code(settings).lineHeight
        return ceil(max(minimum, lastLine)) + textContainerInset.top + textContainerInset.bottom
    }
}

private final class BlockRow {
    let container: UIView
    let editor: WritingView
    let height: NSLayoutConstraint
    var languageButton: UIButton?
    var languageField: UITextField?
    var copyButton: UIButton?
    var codeScroll: UIScrollView?
    var minimumCodeWidth: NSLayoutConstraint?
    var wrappedWidth: NSLayoutConstraint?
    weak var menuAnchor: UIButton?

    init(container: UIView, editor: WritingView) {
        self.container = container
        self.editor = editor
        height = editor.heightAnchor.constraint(equalToConstant: editor.measuredHeight())
        height.isActive = true
    }
}

private final class AccessoryButton: UIButton {
    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? Ink.border : .clear }
    }
}

private final class WritingToolbar: UIView {
    let undoButton: UIButton
    let redoButton: UIButton

    init(leading: [UIButton], undo: UIButton, redo: UIButton, dismiss: UIButton) {
        undoButton = undo
        redoButton = redo
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 45))
        autoresizingMask = [.flexibleWidth]
        backgroundColor = Ink.surface

        let space = UIView()
        space.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let row = UIStackView(arrangedSubviews: leading + [space, undo, redo, dismiss])
        row.translatesAutoresizingMaskIntoConstraints = false
        row.alignment = .center
        row.spacing = 2
        addSubview(row)

        let separator = UIView()
        separator.translatesAutoresizingMaskIntoConstraints = false
        separator.backgroundColor = Ink.border
        separator.isUserInteractionEnabled = false
        addSubview(separator)
        NSLayoutConstraint.activate([
            separator.topAnchor.constraint(equalTo: topAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
            row.topAnchor.constraint(equalTo: separator.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 6),
            row.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -6),
            row.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize { CGSize(width: UIView.noIntrinsicMetric, height: 45) }
}

final class NotebookController: UIViewController, UITextViewDelegate, UITextFieldDelegate {
    enum ShortcutContext { case editor, menu, hidden }

    private var note: MarkdownNote
    private let onChange: (MarkdownNote) -> Void
    private var settings: EditorSettings
    var blockWasDeleted: ((@escaping () -> Void) -> Void)?
    var onCommand: ((NotebookCommand) -> Void)?
    var shortcutContext = ShortcutContext.editor
    var startingPosition: ViewPosition?
    private var lastSaved: MarkdownNote
    private var undoHistory: [Snapshot] = []
    private var redoHistory: [Snapshot] = []
    private var lastTyping: (id: UUID, time: TimeInterval)?
    private var editBookmark: EditorBookmark?
    private var lastSelection: EditorBookmark?
    private var paperMenu: PaperMenu?
    private weak var menuAnchor: UIView?
    private var inputChange: (block: UUID, range: NSRange, text: String)?

    struct EditorBookmark {
        let block: UUID
        let range: NSRange
        var language = false
    }

    struct ViewPosition {
        let selection: EditorBookmark?
        let offset: CGPoint
    }

    private struct Snapshot {
        let document: MarkdownNote
        let selection: EditorBookmark?
    }
    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private var rows: [UUID: BlockRow] = [:]
    private weak var activeEditor: WritingView?
    private var pendingLanguageID: UUID?
    private var didStart = false
    private var adjustingText = false
    private var caretUpdateScheduled = false
    private var initialFocusID: UUID? {
        note.blocks.last.flatMap { block in
            if case .code(let fence) = block.content, fence.openingBreak.isEmpty { return block.id }
            return nil
        }
    }

    init(document: MarkdownNote, settings: EditorSettings, onChange: @escaping (MarkdownNote) -> Void) {
        note = document
        lastSaved = document
        self.settings = settings
        self.onChange = onChange
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Ink.paper
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.keyboardDismissMode = .interactive
        scroll.alwaysBounceVertical = true
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.accessibilityIdentifier = "noteScroll"
        view.addSubview(scroll)

        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 5
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: scroll.frameLayoutGuide.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: scroll.frameLayoutGuide.trailingAnchor, constant: -22),
            stack.widthAnchor.constraint(equalTo: scroll.contentLayoutGuide.widthAnchor, constant: -44)
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapPaper(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        scroll.addGestureRecognizer(tap)
        pendingLanguageID = initialFocusID
        reconcile()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitUserInterfaceStyle.self]) { (controller: NotebookController, _: UITraitCollection) in
            for block in controller.note.blocks {
                if let row = controller.rows[block.id] {
                    row.container.layer.borderColor = Ink.border.resolvedColor(with: controller.traitCollection).cgColor
                    controller.render(block, in: row, replacing: false)
                }
            }
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !didStart else { return }
        didStart = true
        if let startingPosition {
            restorePosition(startingPosition)
            self.startingPosition = nil
        } else if let pendingLanguageID {
            rows[pendingLanguageID]?.languageField?.becomeFirstResponder()
        } else if note.markdown.isEmpty, let first = note.blocks.first {
            focus(first.id)
        } else {
            becomeFirstResponder()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        positionPaperMenu()
        if scroll.bounds.height > 0, scroll.bounds.height != lastViewportHeight {
            lastViewportHeight = scroll.bounds.height
            let endSpace = max(220, floor(scroll.bounds.height * 0.72))
            scroll.contentInset.bottom = endSpace
            scroll.verticalScrollIndicatorInsets.bottom = min(endSpace, 24)
            scheduleCaretUpdate()
        }
    }

    private var lastViewportHeight: CGFloat = 0

    override var canBecomeFirstResponder: Bool { true }

    override var keyCommands: [UIKeyCommand]? {
        guard shortcutContext != .hidden else { return nil }
        return NotebookCommand.allCases.compactMap { command in
            guard command.formatting == nil, let input = command.input else { return nil }
            let key = UIKeyCommand(input: input, modifierFlags: command.modifiers,
                                   action: #selector(performKey(_:)))
            key.discoverabilityTitle = commandTitle(command)
            key.wantsPriorityOverSystemBehavior = true
            return key
        }
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        guard action == #selector(performKey(_:)) else { return super.canPerformAction(action, withSender: sender) }
        if let key = sender as? UIKeyCommand { return command(for: key).map(canExecute) ?? false }
        return shortcutContext != .hidden
    }

    private func canExecute(_ command: NotebookCommand) -> Bool {
        if command == .cancel { return paperMenu != nil }
        if shortcutContext == .menu { return [.newNote, .find, .duplicate, .settings].contains(command) }
        guard shortcutContext == .editor else { return false }
        if command.formatting != nil {
            return activeEditor?.isCode == false && activeEditor?.markedTextRange == nil
        }
        switch command {
        case .undo: return !undoHistory.isEmpty
        case .redo: return !redoHistory.isEmpty
        case .fence: return activeEditor?.markedTextRange == nil
        default: return true
        }
    }

    private func commandTitle(_ command: NotebookCommand) -> String {
        command == .fence && activeEditor?.isCode == true ? "Exit code block" : command.title
    }

    private func command(for key: UIKeyCommand) -> NotebookCommand? {
        NotebookCommand.allCases.first {
            $0.input == key.input && $0.modifiers == key.modifierFlags
        }
    }

    @objc private func performKey(_ key: UIKeyCommand) {
        guard let command = command(for: key), canExecute(command) else { return }
        execute(command)
    }

    private func execute(_ command: NotebookCommand) {
        dismissPaperMenu()
        if let format = command.formatting { applyFormatting(format); return }
        switch command {
        case .cancel: return
        case .fence:
            let enteringLanguage = pendingLanguageID.flatMap { rows[$0]?.languageField?.isFirstResponder } ?? false
            if activeEditor == nil && !enteringLanguage {
                if let lastSelection, rows[lastSelection.block] != nil { restoreEditing(lastSelection) }
                else if let first = note.blocks.first { focus(first.id) }
            }
            fenceButton()
        case .undo: undoEdit()
        case .redo: redoEdit()
        default: onCommand?(command)
        }
    }

    private func blockIndex(_ id: UUID) -> Int? {
        note.blocks.firstIndex { $0.id == id }
    }

    private func reconcile() {
        let current = Set(note.blocks.map(\.id))
        for id in Array(rows.keys) where !current.contains(id) {
            rows.removeValue(forKey: id)?.container.removeFromSuperview()
        }

        for (index, block) in note.blocks.enumerated() {
            let row: BlockRow
            if let existing = rows[block.id] {
                row = existing
                if stack.arrangedSubviews.firstIndex(of: row.container) != index {
                    stack.removeArrangedSubview(row.container)
                    stack.insertArrangedSubview(row.container, at: index)
                }
            } else {
                row = makeRow(block)
                rows[block.id] = row
                stack.insertArrangedSubview(row.container, at: index)
            }
            render(block, in: row, replacing: true)
        }
    }

    private func makeRow(_ block: NoteBlock) -> BlockRow {
        let isCode: Bool
        if case .code = block.content { isCode = true } else { isCode = false }
        let editor = WritingView(id: block.id, isCode: isCode, settings: settings)
        editor.delegate = self
        editor.formatFromKeyboard = { [weak self, weak editor] format in
            guard let self, let editor, self.activeEditor === editor else { return }
            self.applyFormatting(format)
        }
        editor.inputAccessoryView = settings.toolbar ? toolbar(forCode: isCode) : nil
        editor.removeWhenEmpty = { [weak self] in self?.removeCode(block.id) ?? false }
        editor.widthChanged = { [weak self, weak editor] in
            guard let self, let editor else { return }
            self.updateHeight(editor)
        }
        guard isCode else { return BlockRow(container: editor, editor: editor) }

        let codeScroll = UIScrollView()
        codeScroll.translatesAutoresizingMaskIntoConstraints = false
        codeScroll.showsVerticalScrollIndicator = false
        codeScroll.showsHorizontalScrollIndicator = !settings.wrapCode
        codeScroll.isDirectionalLockEnabled = true
        codeScroll.contentInsetAdjustmentBehavior = .never
        codeScroll.accessibilityIdentifier = "codeScroll"

        let card = UIView()
        card.backgroundColor = Ink.codePaper
        card.layer.cornerRadius = 5
        card.layer.cornerCurve = .continuous
        card.layer.borderColor = Ink.border.resolvedColor(with: traitCollection).cgColor
        card.layer.borderWidth = 1 / UIScreen.main.scale
        card.clipsToBounds = true

        let header = UIStackView()
        header.alignment = .center
        header.spacing = 3
        header.translatesAutoresizingMaskIntoConstraints = false

        let label = UIButton(type: .system)
        label.tintColor = Ink.markup
        label.contentHorizontalAlignment = .leading
        label.titleLabel?.font = .preferredFont(forTextStyle: .footnote)
        label.titleLabel?.adjustsFontForContentSizeCategory = true
        label.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        label.accessibilityIdentifier = "codeLanguage"
        label.addAction(UIAction { [weak self] _ in self?.editLanguage(block.id) }, for: .touchUpInside)

        let field = UITextField()
        field.placeholder = "Language (optional)"
        field.font = .preferredFont(forTextStyle: .subheadline)
        field.adjustsFontForContentSizeCategory = true
        field.textColor = Ink.text
        field.tintColor = Ink.accent
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.autocapitalizationType = .none
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.smartInsertDeleteType = .no
        field.returnKeyType = .continue
        field.accessibilityIdentifier = "fenceLanguage"
        field.inputAccessoryView = settings.toolbar ? toolbar(forCode: true, pending: true) : nil
        field.delegate = self
        field.addAction(UIAction { [weak self, weak field] _ in
            guard let self, let index = self.blockIndex(block.id), let field,
                  case .code(var fence) = self.note.blocks[index].content else { return }
            self.editBookmark = self.bookmark()
            fence.info = (field.text ?? "").filter { $0 != "`" && !$0.isNewline }
            self.note.blocks[index].content = .code(fence)
            self.save(typing: block.id)
        }, for: .editingChanged)

        let copy = UIButton(type: .system)
        copy.tintColor = Ink.accent
        copy.setImage(UIImage(systemName: "doc.on.doc"), for: .normal)
        copy.accessibilityLabel = "Copy code"
        copy.accessibilityIdentifier = "copyCode"
        copy.addAction(UIAction { [weak self] _ in self?.copyCode(block.id) }, for: .touchUpInside)
        copy.widthAnchor.constraint(equalToConstant: 44).isActive = true
        copy.heightAnchor.constraint(equalToConstant: 44).isActive = true

        let options = UIButton(type: .system)
        options.tintColor = Ink.markup
        options.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        options.accessibilityLabel = "Code block actions"
        options.accessibilityIdentifier = "codeBlockActions"
        options.addAction(UIAction { [weak self, weak options] _ in
            guard let options else { return }
            self?.showCodeMenu(block.id, from: options)
        }, for: .touchUpInside)
        header.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(codeHeaderPressed)))
        options.widthAnchor.constraint(equalToConstant: 44).isActive = true
        options.heightAnchor.constraint(equalToConstant: 44).isActive = true

        header.addArrangedSubview(label)
        header.addArrangedSubview(field)
        header.addArrangedSubview(copy)
        header.addArrangedSubview(options)
        card.addSubview(header)
        card.addSubview(codeScroll)
        codeScroll.addSubview(editor)
        let matchWidth = editor.widthAnchor.constraint(equalTo: codeScroll.frameLayoutGuide.widthAnchor)
        matchWidth.priority = .defaultHigh
        let wrappedWidth = editor.widthAnchor.constraint(equalTo: codeScroll.frameLayoutGuide.widthAnchor)
        let minimumCodeWidth = editor.widthAnchor.constraint(greaterThanOrEqualToConstant: 0)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: card.topAnchor, constant: 2),
            header.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 14),
            header.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -4),
            codeScroll.topAnchor.constraint(equalTo: header.bottomAnchor),
            codeScroll.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            codeScroll.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            codeScroll.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            editor.topAnchor.constraint(equalTo: codeScroll.contentLayoutGuide.topAnchor),
            editor.leadingAnchor.constraint(equalTo: codeScroll.contentLayoutGuide.leadingAnchor),
            editor.trailingAnchor.constraint(equalTo: codeScroll.contentLayoutGuide.trailingAnchor),
            editor.bottomAnchor.constraint(equalTo: codeScroll.contentLayoutGuide.bottomAnchor),
            editor.heightAnchor.constraint(equalTo: codeScroll.frameLayoutGuide.heightAnchor),
            matchWidth, minimumCodeWidth
        ])

        let row = BlockRow(container: card, editor: editor)
        row.languageButton = label
        row.languageField = field
        row.copyButton = copy
        row.codeScroll = codeScroll
        row.minimumCodeWidth = minimumCodeWidth
        row.wrappedWidth = wrappedWidth
        row.menuAnchor = options
        return row
    }

    private func render(_ block: NoteBlock, in row: BlockRow, replacing: Bool, proseEditing: Bool? = nil) {
        let editor = row.editor
        switch block.content {
        case .prose(let source):
            guard editor.markedTextRange == nil else { return }
            let editing = proseEditing ?? editor.isFirstResponder
            let followedByCode = blockIndex(block.id).map { index in
                guard index + 1 < note.blocks.count else { return false }
                if case .code = note.blocks[index + 1].content { return true }
                return false
            } ?? false
            let projection = ProseMarkup(source)
            let styled = ProseInk.render(projection, settings: settings, hideTrailingBreak: followedByCode && !editing)
            editor.projection = projection
            editor.committedDisplay = styled.string
            setText(styled, in: editor)
        case .code(let fence):
            let tag = fence.language
            let name = Ink.languageNames[tag.lowercased()] ?? (tag.isEmpty ? "Plain text" : tag)
            let isPending = pendingLanguageID == block.id
            row.languageButton?.setTitle(name, for: .normal)
            row.languageButton?.accessibilityHint = "Change the code language"
            row.languageButton?.isHidden = isPending
            row.languageField?.isHidden = !isPending
            if row.languageField?.text != fence.info { row.languageField?.text = fence.info }
            row.copyButton?.isEnabled = !fence.text.isEmpty
            setText(Ink.codeAttributes(fence.text, language: tag, settings: settings), in: editor)
            if settings.wrapCode {
                row.minimumCodeWidth?.isActive = false
                row.wrappedWidth?.isActive = true
                row.codeScroll?.setContentOffset(.zero, animated: false)
            } else {
                row.wrappedWidth?.isActive = false
                row.minimumCodeWidth?.constant = editor.requiredCodeWidth()
                row.minimumCodeWidth?.isActive = true
            }
            row.codeScroll?.isScrollEnabled = !settings.wrapCode
            row.codeScroll?.showsHorizontalScrollIndicator = !settings.wrapCode
        }
        updateHeight(editor)
    }

    private func setText(_ attributed: NSAttributedString, in editor: WritingView) {
        guard editor.markedTextRange == nil else { return }
        let wasAdjusting = adjustingText
        adjustingText = true
        let selection = editor.selectedRange
        if editor.text != attributed.string {
            editor.attributedText = attributed
        } else if attributed.length > 0 {
            editor.textStorage.beginEditing()
            attributed.enumerateAttributes(in: NSRange(location: 0, length: attributed.length)) { attributes, range, _ in
                editor.textStorage.setAttributes(attributes, range: range)
            }
            editor.textStorage.endEditing()
        }
        if selection.location != NSNotFound {
            let location = min(selection.location, attributed.length)
            let clamped = NSRange(location: location, length: min(selection.length, attributed.length - location))
            if editor.selectedRange != clamped { editor.selectedRange = clamped }
        }
        updateTypingAttributes(editor)
        adjustingText = wasAdjusting
    }

    private func updateTypingAttributes(_ editor: WritingView) {
        if editor.isCode {
            editor.typingAttributes = [.font: Ink.code(settings), .foregroundColor: Ink.text]
        } else {
            let caret = editor.selectedRange.location
            let styles = editor.pendingStyles ?? editor.projection?.styles(at: caret) ?? []
            editor.typingAttributes = ProseInk.inline(styles, settings: settings)
        }
    }

    private func select(_ range: NSRange, in editor: WritingView) {
        let prior = adjustingText
        adjustingText = true
        let length = (editor.text ?? "").utf16.count
        let start = min(range.location, length)
        editor.selectedRange = NSRange(location: start, length: min(range.length, length - start))
        updateTypingAttributes(editor)
        adjustingText = prior
    }

    private func updateHeight(_ editor: WritingView) {
        guard let row = rows[editor.blockID], editor.bounds.width > 0 else { return }
        let newHeight = editor.measuredHeight()
        if row.height.constant != newHeight { row.height.constant = newHeight }
    }

    func applySettings(_ updated: EditorSettings) {
        guard settings != updated else { return }
        settings = updated
        for block in note.blocks {
            guard let row = rows[block.id] else { continue }
            row.editor.configure(settings)
            row.editor.inputAccessoryView = settings.toolbar ? toolbar(forCode: row.editor.isCode) : nil
            row.languageField?.inputAccessoryView = settings.toolbar ? toolbar(forCode: true, pending: true) : nil
            if row.editor.isFirstResponder { row.editor.reloadInputViews() }
            if row.languageField?.isFirstResponder == true { row.languageField?.reloadInputViews() }
            render(block, in: row, replacing: false)
        }
    }

    func bookmark() -> EditorBookmark? {
        if let pendingLanguageID, rows[pendingLanguageID]?.languageField?.isFirstResponder == true {
            return EditorBookmark(block: pendingLanguageID, range: NSRange(location: 0, length: 0), language: true)
        }
        guard let editor = activeEditor, editor.isFirstResponder else { return nil }
        let range = editor.projection?.sourceRange(editor.selectedRange) ?? editor.selectedRange
        return EditorBookmark(block: editor.blockID, range: range)
    }

    func suspendEditing() -> EditorBookmark? {
        let position = bookmark()
        dismissPaperMenu()
        view.endEditing(true)
        becomeFirstResponder()
        return position
    }

    func leaveNote() -> ViewPosition {
        let position = ViewPosition(selection: bookmark() ?? lastSelection, offset: scroll.contentOffset)
        _ = suspendEditing()
        return position
    }

    func restorePosition(_ position: ViewPosition) {
        lastSelection = position.selection
        if let selection = position.selection, let row = rows[selection.block], !selection.language {
            select(row.editor.projection?.displayRange(selection.range) ?? selection.range, in: row.editor)
        }
        view.layoutIfNeeded()
        let limit = max(0, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
        scroll.setContentOffset(CGPoint(x: 0, y: min(max(0, position.offset.y), limit)), animated: false)
        becomeFirstResponder()
    }

    func restoreEditing(_ position: EditorBookmark?) {
        guard let position, let row = rows[position.block] else { return }
        if position.language && pendingLanguageID == position.block {
            row.languageField?.becomeFirstResponder()
            return
        }
        focus(position.block, at: position.range.location)
        select(row.editor.projection?.displayRange(position.range) ?? position.range, in: row.editor)
    }

    func reveal(_ blockID: UUID, selection: NSRange? = nil) {
        guard let row = rows[blockID] else { return }
        if let selection {
            restoreEditing(EditorBookmark(block: blockID, range: selection))
        } else {
            view.layoutIfNeeded()
            scroll.scrollRectToVisible(row.container.convert(row.container.bounds, to: scroll).insetBy(dx: 0, dy: -14),
                                       animated: !UIAccessibility.isReduceMotionEnabled)
            UIAccessibility.post(notification: .layoutChanged, argument: row.editor)
        }
    }

    private func applyFormatting(_ format: NoteFormatting) {
        guard let editor = activeEditor, !editor.isCode, editor.markedTextRange == nil,
              let projection = editor.projection, let index = blockIndex(editor.blockID),
              let row = rows[editor.blockID] else { return }
        let selection = editor.selectedRange
        if format.isInline && selection.length == 0 {
            var styles = editor.pendingStyles ?? projection.styles(at: selection.location)
            if styles.contains(format) { styles.remove(format) } else { styles.insert(format) }
            editor.pendingStyles = styles
            editor.pendingCaret = selection.location
            updateTypingAttributes(editor)
            UIAccessibility.post(notification: .announcement, argument: format.label + (styles.contains(format) ? " on" : " off"))
            return
        }
        editBookmark = bookmark()
        let change = projection.formatted(format, range: selection)
        editor.pendingStyles = nil
        editor.pendingCaret = nil
        note.blocks[index].content = .prose(change.text)
        render(note.blocks[index], in: row, replacing: true)
        select(change.selection, in: editor)
        save()
    }

    func replaceSource(_ source: String) {
        guard !source.utf16.elementsEqual(note.markdown.utf16) else { return }
        note.replaceMarkdown(source)
        pendingLanguageID = initialFocusID
        reconcile()
        save()
    }

    private func save(typing id: UUID? = nil) {
        guard note != lastSaved else { editBookmark = nil; return }
        let now = ProcessInfo.processInfo.systemUptime
        let continuing = id != nil && id == lastTyping?.id && now - (lastTyping?.time ?? 0) < 0.8
        if !continuing {
            undoHistory.append(Snapshot(document: lastSaved, selection: editBookmark ?? bookmark()))
            if undoHistory.count > 60 { undoHistory.removeFirst() }
        }
        lastTyping = id.map { ($0, now) }
        editBookmark = nil
        redoHistory.removeAll()
        lastSaved = note
        onChange(note)
        refreshHistoryButtons()
    }

    private func applyHistory(_ snapshot: Snapshot) {
        let current = suspendEditing()
        note = snapshot.document
        lastSaved = note
        pendingLanguageID = initialFocusID
        lastTyping = nil
        editBookmark = nil
        reconcile()
        onChange(note)
        refreshHistoryButtons()
        let requested = snapshot.selection ?? current
        if let requested, rows[requested.block] != nil { restoreEditing(requested) }
        else if current != nil, let first = note.blocks.first { focus(first.id) }
    }

    @objc private func undoEdit() {
        guard let snapshot = undoHistory.popLast() else { return }
        redoHistory.append(Snapshot(document: note, selection: bookmark()))
        applyHistory(snapshot)
    }

    @objc private func redoEdit() {
        guard let snapshot = redoHistory.popLast() else { return }
        undoHistory.append(Snapshot(document: note, selection: bookmark()))
        applyHistory(snapshot)
    }

    private func refreshHistoryButtons() {
        for row in rows.values {
            for bar in [row.editor.inputAccessoryView, row.languageField?.inputAccessoryView].compactMap({ $0 as? WritingToolbar }) {
                bar.undoButton.isEnabled = !undoHistory.isEmpty
                bar.redoButton.isEnabled = !redoHistory.isEmpty
            }
        }
    }

    private func focus(_ id: UUID, at offset: Int = 0) {
        guard let row = rows[id] else { return }
        view.layoutIfNeeded()
        row.editor.becomeFirstResponder()
        let display = row.editor.projection?.displayOffset(offset) ?? offset
        select(NSRange(location: display, length: 0), in: row.editor)
        scheduleCaretUpdate()
    }

    private func focusSoon(_ id: UUID, at offset: Int = 0) {
        DispatchQueue.main.async { [weak self] in self?.focus(id, at: offset) }
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        guard let editor = textView as? WritingView else { return }
        activeEditor = editor
        if editor.isCode && pendingLanguageID == editor.blockID {
            beginCode(editor.blockID, focusEditor: false)
        }
        if !editor.isCode, let index = blockIndex(editor.blockID), let row = rows[editor.blockID] {
            render(note.blocks[index], in: row, replacing: false, proseEditing: true)
        }
        scheduleCaretUpdate()
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        guard let editor = textView as? WritingView else { return }
        let range = editor.projection?.sourceRange(editor.selectedRange) ?? editor.selectedRange
        lastSelection = EditorBookmark(block: editor.blockID, range: range)
        if activeEditor === editor { activeEditor = nil }
        editor.pendingStyles = nil
        editor.pendingCaret = nil
        if !editor.isCode, let index = blockIndex(editor.blockID), let row = rows[editor.blockID] {
            render(note.blocks[index], in: row, replacing: true, proseEditing: false)
        }
    }

    func textViewDidChange(_ textView: UITextView) {
        guard !adjustingText, let editor = textView as? WritingView, editor.markedTextRange == nil,
              let index = blockIndex(editor.blockID) else { return }
        dismissPaperMenu()
        switch note.blocks[index].content {
        case .prose:
            guard let projection = editor.projection,
                  let prior = editor.committedDisplay else { return }
            defer { inputChange = nil }
            let current = editor.text ?? ""
            let requested = inputChange.flatMap { input -> (range: NSRange, text: String)? in
                guard input.block == editor.blockID, NSMaxRange(input.range) <= prior.utf16.count,
                      ((prior as NSString).replacingCharacters(in: input.range, with: input.text))
                          .utf16.elementsEqual(current.utf16) else { return nil }
                return (input.range, input.text)
            }
            guard let edit = requested ?? ProseMarkup.difference(from: prior, to: current) else { return }
            let styles = edit.range.length == 0 && editor.pendingCaret == edit.range.location ? editor.pendingStyles : nil
            let change = projection.replacing(edit.range, with: edit.text, typingStyles: styles)
            let newProjection = ProseMarkup(change.text)
            let caret = newProjection.sourceOffset(change.selection.location)
            if styles?.isEmpty != false,
               recognizeFence(in: change.text, at: caret, typed: edit.text, index: index) { return }
            note.blocks[index].content = .prose(change.text)
            editor.pendingStyles = styles
            editor.pendingCaret = styles == nil ? nil : change.selection.location
            if let row = rows[editor.blockID] { render(note.blocks[index], in: row, replacing: false) }
            select(change.selection, in: editor)
        case .code(var fence):
            fence.replaceText(editor.text)
            note.blocks[index].content = .code(fence)
            if let row = rows[editor.blockID] { render(note.blocks[index], in: row, replacing: false) }
        }
        save(typing: editor.blockID)
        scheduleCaretUpdate()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard !adjustingText, let editor = textView as? WritingView, editor.markedTextRange == nil else { return }
        if !editor.isCode, editor.text == editor.committedDisplay {
            if editor.pendingCaret != editor.selectedRange.location || editor.selectedRange.length != 0 {
                editor.pendingCaret = nil
                editor.pendingStyles = nil
            }
            updateTypingAttributes(editor)
        }
        scheduleCaretUpdate()
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard let editor = textView as? WritingView, editor.markedTextRange == nil,
              let index = blockIndex(editor.blockID) else { return true }
        editBookmark = bookmark()
        if !editor.isCode {
            inputChange = (editor.blockID, range, text)
            return true
        }
        guard text == "`" || text == "```" else { return true }
        let candidate = ((editor.text ?? "") as NSString).replacingCharacters(in: range, with: text)
        let inserted = NSRange(location: range.location, length: text.utf16.count)
        let parts = MarkdownNote.lines(around: inserted, in: candidate)
        guard MarkdownNote.isClosing(parts.line) else { return true }
        exitCode(index, before: parts.before, closingLine: parts.line, after: parts.after)
        return false
    }

    private func recognizeFence(in candidate: String, at caret: Int, typed text: String, index: Int) -> Bool {
        if (text == "`" || text == "```"), caret >= text.utf16.count {
            let inserted = NSRange(location: caret - text.utf16.count, length: text.utf16.count)
            let parts = MarkdownNote.lines(around: inserted, in: candidate)
            if parts.line.hasPrefix("```"), caret == parts.before.utf16.count + 3 {
                let remainder = String(parts.line.dropFirst(3))
                let after = remainder.isEmpty ? parts.after : remainder + parts.ending + parts.after
                let hasFollowingContent = !after.isEmpty || index + 1 < note.blocks.count
                var fence = CodeFence(ticks: "```", info: "", openingBreak: parts.ending)
                if hasFollowingContent { fence.finish() }
                let code = NoteBlock(content: .code(fence))
                pendingLanguageID = code.id
                splitProse(index, before: parts.before, code: code, after: after)
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.view.layoutIfNeeded()
                    self.rows[code.id]?.languageField?.becomeFirstResponder()
                    self.scheduleCaretUpdate()
                }
                return true
            }
        }
        if text.contains("`") || text.contains(where: \.isNewline) {
            let parsed = MarkdownNote.parse(candidate)
            if parsed.contains(where: { if case .code = $0 { return true }; return false }) {
                replaceWithPastedBlocks(index, content: parsed, caret: caret)
                return true
            }
        }
        return false
    }

    private func splitProse(_ index: Int, before: String, code: NoteBlock, after: String) {
        var replacement: [NoteBlock] = []
        if !before.isEmpty {
            note.blocks[index].content = .prose(before)
            replacement.append(note.blocks[index])
        }
        replacement.append(code)
        if !after.isEmpty { replacement.append(NoteBlock(content: .prose(after))) }
        note.blocks.replaceSubrange(index...index, with: replacement)
        reconcile()
        save()
    }

    private func replaceWithPastedBlocks(_ index: Int, content: [NoteContent], caret: Int) {
        var replacement = content.map { NoteBlock(content: $0) }
        if case .prose = replacement[0].content {
            note.blocks[index].content = replacement[0].content
            replacement[0] = note.blocks[index]
        }
        var remaining = caret
        var destination = replacement.last!.id
        var offset = 0
        for block in replacement {
            let length = block.content.markdown.utf16.count
            if remaining < length || block.id == replacement.last?.id {
                destination = block.id
                switch block.content {
                case .prose: offset = remaining
                case .code(let fence): offset = max(0, remaining - (fence.ticks + fence.info + fence.openingBreak).utf16.count)
                }
                break
            }
            remaining -= length
        }

        // An unclosed paste in the middle of the document must not swallow later boxes on reload.
        if index + 1 < note.blocks.count, let last = replacement.indices.last,
           case .code(var fence) = replacement[last].content, fence.closing == nil {
            fence.finish()
            replacement[last].content = .code(fence)
        }
        note.blocks.replaceSubrange(index...index, with: replacement)
        reconcile()
        save()
        focusSoon(destination, at: offset)
    }

    func textField(_ textField: UITextField, shouldChangeCharactersIn range: NSRange,
                   replacementString string: String) -> Bool {
        !string.contains("`") && !string.contains(where: \.isNewline)
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if let pendingLanguageID { beginCode(pendingLanguageID, focusEditor: true) }
        return false
    }

    private func beginCode(_ id: UUID, focusEditor: Bool) {
        guard let index = blockIndex(id), case .code(var fence) = note.blocks[index].content else { return }
        if fence.openingBreak.isEmpty { fence.openingBreak = "\n" }
        note.blocks[index].content = .code(fence)
        pendingLanguageID = nil
        if focusEditor { focus(id) }
        if let row = rows[id] { render(note.blocks[index], in: row, replacing: true) }
        save()
    }

    private func exitCode(_ index: Int, before: String? = nil, closingLine: String? = nil, after: String = "") {
        guard case .code(var fence) = note.blocks[index].content else { return }
        if var before {
            let separator = before.last.flatMap { $0.isNewline ? String($0) : nil } ?? ""
            if !separator.isEmpty { before.removeLast() }
            fence.text = before
            fence.closingBreak = separator
        }
        if let closingLine {
            let ticks = closingLine.prefix(while: { $0 == "`" })
            let closing = ticks.count >= fence.ticks.count ? closingLine
                : fence.ticks + closingLine.dropFirst(ticks.count)
            fence.closing = closing + (fence.openingBreak.isEmpty ? "\n" : fence.openingBreak)
        }
        fence.finish()
        note.blocks[index].content = .code(fence)

        let next = index + 1
        let id: UUID
        if next < note.blocks.count, case .prose(let existing) = note.blocks[next].content {
            let separator = !after.isEmpty && !existing.isEmpty && after.last?.isNewline != true ? "\n" : ""
            note.blocks[next].content = .prose(after + separator + existing)
            id = note.blocks[next].id
        } else {
            let prose = NoteBlock(content: .prose(after))
            note.blocks.insert(prose, at: next)
            id = prose.id
        }
        reconcile()
        save()
        focusSoon(id)
    }

    private func toolbar(forCode: Bool, pending: Bool = false) -> WritingToolbar {
        let fence = accessoryButton(pending ? "Start writing code" : (forCode ? "Exit code block" : "Insert code block"),
                                    id: pending ? "startCodeBlock" : (forCode ? "exitCodeBlock" : "insertCodeBlock"))
        fence.setTitle("```", for: .normal)
        fence.titleLabel?.font = Ink.mono(size: 19)
        fence.addTarget(self, action: #selector(fenceButton), for: .touchUpInside)

        let aa = accessoryButton("Format text", id: "formatText")
        aa.setTitle("Aa", for: .normal)
        aa.titleLabel?.font = Ink.menuFont(compatibleWith: traitCollection)
        aa.isEnabled = !forCode
        aa.addAction(UIAction { [weak self, weak aa] _ in
            guard let aa else { return }
            self?.showFormattingMenu(from: aa)
        }, for: .touchUpInside)
        let command = accessoryButton("Commands", id: "editorCommands")
        command.setTitle("⌘", for: .normal)
        command.setTitleColor(Ink.accent, for: .normal)
        command.titleLabel?.font = Ink.mono(size: 18)
        command.addAction(UIAction { [weak self, weak command] _ in
            guard let command else { return }
            self?.showCommandMenu(from: command)
        }, for: .touchUpInside)
        let undo = accessoryButton("Undo", id: "editorUndo", image: "arrow.uturn.backward")
        undo.addTarget(self, action: #selector(undoEdit), for: .touchUpInside)
        undo.isEnabled = !undoHistory.isEmpty
        let redo = accessoryButton("Redo", id: "editorRedo", image: "arrow.uturn.forward")
        redo.addTarget(self, action: #selector(redoEdit), for: .touchUpInside)
        redo.isEnabled = !redoHistory.isEmpty
        let done = accessoryButton("Dismiss keyboard", id: "dismissKeyboard", image: "keyboard.chevron.compact.down")
        done.addTarget(self, action: #selector(dismissKeyboard), for: .touchUpInside)
        return WritingToolbar(leading: [fence, aa, command], undo: undo, redo: redo, dismiss: done)
    }

    private func accessoryButton(_ label: String, id: String, image: String? = nil) -> UIButton {
        let button = AccessoryButton(type: .custom)
        button.layer.cornerRadius = 3
        button.setTitleColor(Ink.text, for: .normal)
        button.setTitleColor(Ink.markup, for: .disabled)
        button.tintColor = Ink.text
        if let image { button.setImage(UIImage(systemName: image)?.withRenderingMode(.alwaysTemplate), for: .normal) }
        button.accessibilityLabel = label
        button.accessibilityIdentifier = id
        button.widthAnchor.constraint(equalToConstant: 44).isActive = true
        button.heightAnchor.constraint(equalToConstant: 44).isActive = true
        return button
    }

    @objc private func fenceButton() {
        if let pendingLanguageID, rows[pendingLanguageID]?.languageField?.isFirstResponder == true {
            beginCode(pendingLanguageID, focusEditor: true)
            return
        }
        guard let editor = activeEditor, let index = blockIndex(editor.blockID) else { return }
        if editor.isCode { editBookmark = bookmark(); exitCode(index); return }

        editBookmark = bookmark()
        guard let projection = editor.projection else { return }
        let source = projection.source as NSString
        let range = projection.sourceRange(editor.selectedRange)
        var before = source.substring(to: range.location)
        let selection = source.substring(with: range)
        let after = source.substring(from: NSMaxRange(range))
        if !before.isEmpty && before.last?.isNewline != true { before += "\n" }
        var fence = CodeFence(ticks: "```", info: "", openingBreak: "\n")
        fence.replaceText(selection)
        fence.finish()
        let code = NoteBlock(content: .code(fence))
        splitProse(index, before: before, code: code, after: after)
        focusSoon(code.id, at: selection.utf16.count)
    }

    private func showFormattingMenu(from anchor: UIView) {
        if paperMenu != nil, menuAnchor === anchor { dismissPaperMenu(); return }
        func group(_ title: String, _ formats: [NoteFormatting]) -> PaperMenu.Item {
            PaperMenu.Item(title: title, accessory: "chevron.right") { [weak self, weak anchor] in
                guard let self, let anchor else { return }
                let back = PaperMenu.Item(title: "Back", accessory: "chevron.left") { [weak self, weak anchor] in
                    self?.dismissPaperMenu()
                    if let anchor { self?.showFormattingMenu(from: anchor) }
                }
                self.paperMenu?.replaceItems([back] + formats.map { format in
                    let keys = NotebookCommand.allCases.first { $0.formatting == format }?.shortcut
                    return PaperMenu.Item(title: format.label, shortcut: keys) { [weak self] in
                        self?.dismissPaperMenu()
                        self?.applyFormatting(format)
                    }
                })
                self.positionPaperMenu()
                UIAccessibility.post(notification: .layoutChanged, argument: self.paperMenu)
            }
        }
        showPaperMenu([
            group("Inline", [.bold, .italic, .underline, .strikethrough, .inlineCode]),
            group("Paragraph", [.title, .heading, .subheading, .blockquote, .divider]),
            group("Lists", [.bulletedList, .numberedList, .checklist])
        ], from: anchor)
    }

    private func showCommandMenu(from anchor: UIView) {
        if paperMenu != nil, menuAnchor === anchor { dismissPaperMenu(); return }
        let items = NotebookCommand.allCases.map { command in
            PaperMenu.Item(title: commandTitle(command), shortcut: command.shortcut,
                           enabled: command == .cancel || canExecute(command)) { [weak self] in
                self?.execute(command)
            }
        }
        showPaperMenu(items, from: anchor)
    }

    private func showPaperMenu(_ items: [PaperMenu.Item], from anchor: UIView) {
        dismissPaperMenu()
        for interaction in activeEditor?.interactions ?? [] {
            (interaction as? UIEditMenuInteraction)?.dismissMenu()
        }
        let menu = PaperMenu(items: items)
        menu.frame = view.bounds
        menu.dismiss = { [weak self] in self?.dismissPaperMenu() }
        paperMenu = menu
        menuAnchor = anchor
        view.addSubview(menu)
        positionPaperMenu()
        UIAccessibility.post(notification: .layoutChanged, argument: menu)
    }

    private func positionPaperMenu() {
        guard let paperMenu, let anchor = menuAnchor, let anchorWindow = anchor.window,
              let targetWindow = view.window else { return }
        let reference = anchor.convert(anchor.bounds, to: anchorWindow)
        let windowRect = targetWindow.convert(reference, from: anchorWindow)
        let rect = view.convert(windowRect, from: targetWindow)
        var visible = view.bounds.insetBy(dx: 8, dy: 6)
        let keyboardTop = view.keyboardLayoutGuide.layoutFrame.minY
        if keyboardTop > 0 { visible.size.height = min(visible.height, keyboardTop - visible.minY - 6) }
        paperMenu.position(near: rect, in: visible)
    }

    private func dismissPaperMenu() {
        guard let menu = paperMenu else { return }
        paperMenu = nil
        menuAnchor = nil
        menu.removeFromSuperview()
    }

    @objc private func codeHeaderPressed(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began,
              let (id, row) = rows.first(where: { $0.value.menuAnchor?.superview === gesture.view }),
              let anchor = row.menuAnchor else { return }
        showCodeMenu(id, from: anchor)
    }

    private func showCodeMenu(_ id: UUID, from anchor: UIView) {
        func item(_ title: String, destructive: Bool = false,
                  _ action: @escaping (NotebookController) -> Void) -> PaperMenu.Item {
            PaperMenu.Item(title: title, destructive: destructive) { [weak self] in
                guard let self else { return }
                self.dismissPaperMenu()
                action(self)
            }
        }
        showPaperMenu([
            item("Copy") { $0.copyCode(id) },
            item("Change language") { $0.editLanguage(id) },
            item("Duplicate block") { $0.duplicateCode(id) },
            item("Delete block", destructive: true) { $0.removeCode(id) }
        ], from: anchor)
    }

    @objc private func dismissKeyboard() { _ = suspendEditing() }

    @objc private func tapPaper(_ gesture: UITapGestureRecognizer) {
        guard let last = note.blocks.last, let row = rows[last.id] else { return }
        let location = gesture.location(in: stack)
        if location.y < row.container.frame.maxY {
            if let index = note.blocks.firstIndex(where: {
                guard let row = rows[$0.id], !$0.content.markdown.isEmpty else { return false }
                return row.container.frame.minY > location.y
            }), case .prose = note.blocks[index].content {
                focus(note.blocks[index].id)
            }
            return
        }
        switch last.content {
        case .prose(let source):
            focus(last.id, at: source.utf16.count)
        case .code:
            if pendingLanguageID == last.id { beginCode(last.id, focusEditor: false) }
            exitCode(note.blocks.count - 1)
        }
    }

    @discardableResult
    private func removeCode(_ id: UUID) -> Bool {
        editBookmark = bookmark()
        let wasEditing = activeEditor?.blockID == id || pendingLanguageID == id
        let prior = blockIndex(id).flatMap { $0 > 0 ? note.blocks[$0 - 1].content.markdown.utf16.count : nil } ?? 0
        guard let target = note.removeCode(id) else { return false }
        if pendingLanguageID == id { pendingLanguageID = nil }
        reconcile()
        save()
        let deletion = note
        blockWasDeleted? { [weak self] in
            guard let self, self.note == deletion else { return }
            self.undoEdit()
        }
        if wasEditing { focusSoon(target, at: prior) }
        UIAccessibility.post(notification: .announcement, argument: "Code block deleted. Undo is available.")
        return true
    }

    private func duplicateCode(_ id: UUID) {
        editBookmark = bookmark()
        guard let duplicate = note.duplicateCode(id) else { return }
        if pendingLanguageID == id { pendingLanguageID = nil }
        reconcile()
        save()
        reveal(duplicate)
    }

    private func copyCode(_ id: UUID) {
        guard let index = blockIndex(id), case .code(let fence) = note.blocks[index].content,
              let button = rows[id]?.copyButton else { return }
        UIPasteboard.general.string = fence.text
        button.setImage(UIImage(systemName: "checkmark"), for: .normal)
        UIAccessibility.post(notification: .announcement, argument: "Code copied")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [weak button] in
            button?.setImage(UIImage(systemName: "doc.on.doc"), for: .normal)
        }
    }

    private func editLanguage(_ id: UUID) {
        guard let index = blockIndex(id), case .code(let original) = note.blocks[index].content else { return }
        let alert = UIAlertController(title: "Code language", message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = original.language
            field.placeholder = "Plain text"
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
            field.smartQuotesType = .no
            field.smartDashesType = .no
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Done", style: .default) { [weak self, weak alert] _ in
            guard let self, let index = self.blockIndex(id),
                  case .code(var fence) = self.note.blocks[index].content,
                  let row = self.rows[id] else { return }
            let language = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if language != original.language {
                self.editBookmark = self.bookmark()
                fence.info = language.filter { $0 != "`" && !$0.isNewline }
                self.note.blocks[index].content = .code(fence)
                self.render(self.note.blocks[index], in: row, replacing: true)
                self.save()
            }
        })
        present(alert, animated: true)
    }

    private func scheduleCaretUpdate() {
        guard !caretUpdateScheduled else { return }
        caretUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.caretUpdateScheduled = false
            guard !self.scroll.isDragging, !self.scroll.isDecelerating else { return }
            self.view.layoutIfNeeded()
            if let editor = self.activeEditor, editor.isFirstResponder,
               let selection = editor.selectedTextRange {
                let caret = editor.caretRect(for: selection.end)
                if !self.settings.wrapCode, let codeScroll = self.rows[editor.blockID]?.codeScroll, !codeScroll.isDragging {
                    let horizontalCaret = editor.convert(caret, to: codeScroll)
                    codeScroll.scrollRectToVisible(horizontalCaret.insetBy(dx: -14, dy: 0), animated: false)
                }
                let verticalCaret = editor.convert(caret, to: self.scroll)
                self.scroll.scrollRectToVisible(CGRect(x: 0, y: verticalCaret.minY - 16,
                                                       width: 1, height: verticalCaret.height + 32), animated: false)
            } else if let id = self.pendingLanguageID, let field = self.rows[id]?.languageField,
                      field.isFirstResponder {
                self.scroll.scrollRectToVisible(field.convert(field.bounds, to: self.scroll).insetBy(dx: 0, dy: -12),
                                                animated: false)
            }
        }
    }
}

extension NotebookController: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var candidate = touch.view
        while let view = candidate, view !== scroll {
            if view is UITextView || view is UIControl { return false }
            candidate = view.superview
        }
        return true
    }
}
