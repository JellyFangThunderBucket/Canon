import UIKit

/// A small editor menu that leaves the native text input and selection in place.
final class PaperMenu: UIView {
    struct Item {
        let title: String
        var symbol: String? = nil
        var accessory: String? = nil
        var destructive = false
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
        canvas.layer.cornerRadius = 5
        canvas.layer.cornerCurve = .continuous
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
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            row.addAction(UIAction { _ in item.action() }, for: .touchUpInside)
            let content = UIStackView()
            content.translatesAutoresizingMaskIntoConstraints = false
            content.alignment = .center
            content.spacing = 8
            content.isUserInteractionEnabled = false

            if let symbol = item.symbol {
                let icon = UIImageView(image: UIImage(systemName: symbol))
                icon.tintColor = item.destructive ? .systemRed : Ink.accent
                icon.contentMode = .scaleAspectFit
                icon.widthAnchor.constraint(equalToConstant: 19).isActive = true
                icon.heightAnchor.constraint(equalToConstant: 19).isActive = true
                content.addArrangedSubview(icon)
            }
            let title = UILabel()
            title.text = item.title
            title.font = .preferredFont(forTextStyle: .subheadline)
            title.adjustsFontForContentSizeCategory = true
            title.textColor = item.destructive ? .systemRed : Ink.text
            title.numberOfLines = 0
            content.addArrangedSubview(title)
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
        let font = UIFont.preferredFont(forTextStyle: .subheadline)
        let idealWidth = items.map { item in
            let iconSpace: CGFloat = item.symbol == nil ? 0 : 27
            let arrowSpace: CGFloat = item.accessory == nil ? 0 : 20
            return (item.title as NSString).size(withAttributes: [.font: font]).width + iconSpace + arrowSpace + 26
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
        let height = min(max(44, naturalHeight), max(44, placeBelow ? below : above), visible.height)
        let x = min(max(visible.minX, anchor.midX - width / 2), visible.maxX - width)
        let y = min(max(visible.minY, placeBelow ? bottom + 6 : top - 6 - height), visible.maxY - height)
        canvas.frame = CGRect(x: x, y: y, width: width, height: height)
    }
}
