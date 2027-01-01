import UIKit

/// A small editor menu that leaves the native text input and selection in place.
final class PaperMenu: UIView {
    struct Item {
        let title: String
        var shortcut: String? = nil
        var accessory: String? = nil
        var destructive = false
        var enabled = true
        var action: () -> Void
    }

    private let canvas = UIScrollView()
    private let stack = UIStackView()
    private let backdrop = UIButton(type: .custom)
    private var items: [Item] = []
    var dismiss: (() -> Void)?

    init(items: [Item]) {
        super.init(frame: .zero)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        accessibilityViewIsModal = true
        backdrop.accessibilityLabel = "Dismiss menu"
        backdrop.accessibilityIdentifier = "dismissPaperMenu"
        backdrop.addAction(UIAction { [weak self] _ in self?.dismiss?() }, for: .touchUpInside)
        addSubview(backdrop)

        canvas.backgroundColor = Ink.surface
        canvas.layer.cornerRadius = 3
        canvas.layer.borderWidth = 1 / UIScreen.main.scale
        canvas.clipsToBounds = true
        canvas.alwaysBounceVertical = false
        canvas.alwaysBounceHorizontal = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.accessibilityIdentifier = "paperMenu"
        addSubview(canvas)

        stack.axis = .vertical
        stack.translatesAutoresizingMaskIntoConstraints = false
        canvas.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: canvas.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: canvas.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: canvas.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: canvas.contentLayoutGuide.bottomAnchor),
            stack.widthAnchor.constraint(equalTo: canvas.frameLayoutGuide.widthAnchor)
        ])
        replaceItems(items)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func accessibilityPerformEscape() -> Bool {
        dismiss?()
        return true
    }

    func replaceItems(_ items: [Item]) {
        self.items = items
        for row in stack.arrangedSubviews { row.removeFromSuperview() }
        for (index, item) in items.enumerated() {
            let row = UIButton(type: .custom)
            row.accessibilityLabel = item.title
            row.accessibilityHint = item.shortcut
            row.isEnabled = item.enabled
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            row.addAction(UIAction { _ in item.action() }, for: .touchUpInside)
            let content = UIStackView()
            content.translatesAutoresizingMaskIntoConstraints = false
            content.alignment = .center
            content.spacing = 8
            content.isUserInteractionEnabled = false

            let title = UILabel()
            title.text = item.title
            title.font = Ink.menuFont(compatibleWith: traitCollection)
            title.adjustsFontForContentSizeCategory = true
            title.textColor = item.destructive ? Ink.destructive : Ink.text
            title.alpha = item.enabled ? 1 : 0.45
            title.adjustsFontSizeToFitWidth = true
            title.minimumScaleFactor = 0.5
            content.addArrangedSubview(title)
            if let shortcut = item.shortcut {
                let keys = UILabel()
                keys.text = shortcut
                keys.font = Ink.mono(size: 13)
                keys.textColor = Ink.markup
                keys.textAlignment = .right
                keys.setContentHuggingPriority(.required, for: .horizontal)
                keys.setContentCompressionResistancePriority(.required, for: .horizontal)
                content.addArrangedSubview(keys)
            }
            if let accessory = item.accessory {
                let icon = UIImageView(image: UIImage(systemName: accessory))
                icon.tintColor = Ink.markup
                icon.contentMode = .scaleAspectFit
                icon.widthAnchor.constraint(equalToConstant: 12).isActive = true
                content.addArrangedSubview(icon)
            }
            row.addSubview(content)
            NSLayoutConstraint.activate([
                content.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 11),
                content.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -11),
                content.topAnchor.constraint(equalTo: row.topAnchor, constant: 7),
                content.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -7)
            ])
            if index + 1 != items.count {
                let rule = UIView()
                rule.translatesAutoresizingMaskIntoConstraints = false
                rule.backgroundColor = Ink.border
                rule.isUserInteractionEnabled = false
                row.addSubview(rule)
                NSLayoutConstraint.activate([
                    rule.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 11),
                    rule.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -11),
                    rule.bottomAnchor.constraint(equalTo: row.bottomAnchor),
                    rule.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale)
                ])
            }
            stack.addArrangedSubview(row)
        }
        canvas.setContentOffset(.zero, animated: false)
    }

    func position(near anchor: CGRect, in visible: CGRect) {
        guard visible.width > 0, visible.height > 0 else { return }
        backdrop.frame = bounds
        canvas.layer.borderColor = Ink.border.resolvedColor(with: traitCollection).cgColor
        let font = Ink.menuFont(compatibleWith: traitCollection)
        let idealWidth = items.map { item in
            let arrowSpace: CGFloat = item.accessory == nil ? 0 : 20
            let shortcutSpace = item.shortcut.map { ($0 as NSString).size(withAttributes: [.font: Ink.mono(size: 13)]).width + 16 } ?? 0
            return (item.title as NSString).size(withAttributes: [.font: font]).width + shortcutSpace + arrowSpace + 26
        }.max() ?? 168
        let width = min(visible.width, max(168, ceil(idealWidth)))
        if canvas.bounds.width != width {
            canvas.frame.size.width = width
            canvas.layoutIfNeeded()
        }
        let naturalHeight = stack.systemLayoutSizeFitting(CGSize(width: width, height: 0),
                                                           withHorizontalFittingPriority: .required,
                                                           verticalFittingPriority: .fittingSizeLevel).height
        let top = min(max(visible.minY, anchor.minY), visible.maxY)
        let bottom = min(max(visible.minY, anchor.maxY), visible.maxY)
        let above = max(0, top - visible.minY - 6)
        let below = max(0, visible.maxY - bottom - 6)
        let placeBelow = below >= naturalHeight || below >= above
        let height = min(max(44, naturalHeight), visible.height)
        let x = min(max(visible.minX, anchor.midX - width / 2), visible.maxX - width)
        let y = min(max(visible.minY, placeBelow ? bottom + 6 : top - 6 - height), visible.maxY - height)
        canvas.frame = CGRect(x: x, y: y, width: width, height: height)
        canvas.isScrollEnabled = naturalHeight > height + 0.5
    }
}
