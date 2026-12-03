import UIKit

/// One button of the bar above the keyboard or of the command panel.
enum Key {
    case cmd(Command), undo, redo, space, enter, backspace, panel, dismiss

    /// SF Symbol name (or nil), short text for buttons with no symbol, and the VoiceOver label.
    var look: (symbol: String?, text: String, label: String) {
        switch self {
        case .undo: return ("arrow.uturn.backward", "", "Undo")
        case .redo: return ("arrow.uturn.forward", "", "Redo")
        case .space: return ("space", "", "Space")
        case .enter: return ("return", "", "Return")
        case .backspace: return ("delete.left", "", "Delete")
        case .panel: return ("square.grid.2x2", "", "Commands")
        case .dismiss: return ("keyboard.chevron.compact.down", "", "Hide keyboard")
        case .cmd(let c):
            switch c {
            case .bold: return ("bold", "", "Bold")
            case .italic: return ("italic", "", "Italic")
            case .strike: return ("strikethrough", "", "Strikethrough")
            case .code: return ("chevron.left.forwardslash.chevron.right", "", "Inline code")
            case .link: return ("link", "", "Link")
            case .heading: return ("textformat.size", "", "Heading")
            case .bullet: return ("list.bullet", "", "Bullet list")
            case .numbered: return ("list.number", "", "Numbered list")
            case .todo: return ("checklist", "", "Todo")
            case .quote: return ("text.quote", "", "Quote")
            case .codeBlock: return ("curlybraces", "", "Code block")
            case .rule: return ("minus", "", "Separator")
            case .table: return ("tablecells", "", "Table")
            case .date: return ("calendar", "", "Date")
            case .indent: return ("increase.indent", "", "Indent")
            case .outdent: return ("decrease.indent", "", "Outdent")
            case .lineUp: return ("arrow.up.to.line", "", "Move line up")
            case .lineDown: return ("arrow.down.to.line", "", "Move line down")
            case .rowAbove: return (nil, "+Row ↑", "Add row above")
            case .rowBelow: return (nil, "+Row ↓", "Add row below")
            case .colLeft: return (nil, "+Col ←", "Add column left")
            case .colRight: return (nil, "+Col →", "Add column right")
            case .deleteRow: return (nil, "−Row", "Delete row")
            case .deleteCol: return (nil, "−Col", "Delete column")
            case .rowUp: return (nil, "Row ↑", "Move row up")
            case .rowDown: return (nil, "Row ↓", "Move row down")
            case .colMoveLeft: return (nil, "Col ←", "Move column left")
            case .colMoveRight: return (nil, "Col →", "Move column right")
            case .alignLeft: return ("text.alignleft", "", "Align column left")
            case .alignCenter: return ("text.aligncenter", "", "Align column center")
            case .alignRight: return ("text.alignright", "", "Align column right")
            case .cellUp: return ("arrow.up", "", "Cell above")
            case .cellDown: return ("arrow.down", "", "Cell below")
            case .cellLeft: return ("arrow.left", "", "Cell to the left")
            case .cellRight: return ("arrow.right", "", "Cell to the right")
            }
        }
    }

    func button(filled: Bool, press: @escaping (Key) -> Void) -> UIButton {
        var config = filled ? UIButton.Configuration.gray() : UIButton.Configuration.plain()
        let (symbol, text, label) = look
        if let symbol, let image = UIImage(systemName: symbol) { config.image = image } else {
            config.attributedTitle = AttributedString(text.isEmpty ? label : text, attributes: AttributeContainer([.font: UIFont.preferredFont(forTextStyle: .footnote)]))
        }
        config.baseForegroundColor = .label
        config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)
        let b = UIButton(configuration: config, primaryAction: UIAction { _ in press(self) })
        b.accessibilityLabel = label
        return b
    }
}

/// The bar above the keyboard.
final class KeyboardBar: UIInputView {
    static let textKeys: [Key] = [.panel, .undo, .redo] + [.todo, .bullet, .numbered, .heading, .bold, .italic, .code, .link, .outdent, .indent].map(Key.cmd)

    init(keys: [Key] = KeyboardBar.textKeys, press: @escaping (Key) -> Void) {
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 46), inputViewStyle: .keyboard)
        autoresizingMask = .flexibleWidth
        let stack = UIStackView(arrangedSubviews: keys.map { k in
            let b = k.button(filled: false, press: press)
            b.widthAnchor.constraint(equalToConstant: 42).isActive = true
            return b
        })
        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.addSubview(stack)
        let hide = Key.dismiss.button(filled: false, press: press)
        for v in [scroll, stack, hide] { v.translatesAutoresizingMaskIntoConstraints = false }
        addSubview(scroll)
        addSubview(hide)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 4),
            scroll.topAnchor.constraint(equalTo: topAnchor), scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.trailingAnchor.constraint(equalTo: hide.leadingAnchor),
            hide.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -4),
            hide.topAnchor.constraint(equalTo: topAnchor), hide.bottomAnchor.constraint(equalTo: bottomAnchor),
            hide.widthAnchor.constraint(equalToConstant: 48),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// Takes the place of the keyboard: a grid of command buttons. One grid for text, one for tables.
final class KeyPanel: UIInputView {
    private let press: (Key) -> Void
    private let grid = UIStackView()
    private static let textKeys: [[Key]] = [
        [.lineUp, .lineDown, .heading, .bold, .italic, .strike].map(Key.cmd),
        [.bullet, .numbered, .todo, .quote, .code, .codeBlock].map(Key.cmd),
        [.outdent, .indent, .link, .table, .rule, .date].map(Key.cmd),
        [.undo, .redo, .space, .enter, .backspace, .panel],
    ]
    private static let tableKeys: [[Key]] = [
        [.rowAbove, .rowBelow, .colLeft, .colRight, .deleteRow, .deleteCol].map(Key.cmd),
        [.rowUp, .rowDown, .colMoveLeft, .colMoveRight, .cellUp, .bold].map(Key.cmd),
        [.alignLeft, .alignCenter, .alignRight, .cellLeft, .cellDown, .cellRight].map(Key.cmd),
        [.undo, .redo, .space, .enter, .backspace, .panel],
    ]

    /// True shows the table buttons.
    var table = false { didSet { if table != oldValue { build() } } }

    init(press: @escaping (Key) -> Void) {
        self.press = press
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 270), inputViewStyle: .keyboard)
        autoresizingMask = .flexibleWidth
        grid.axis = .vertical
        grid.spacing = 6
        grid.distribution = .fillEqually
        grid.translatesAutoresizingMaskIntoConstraints = false
        addSubview(grid)
        NSLayoutConstraint.activate([
            grid.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 6),
            grid.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -6),
            grid.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            grid.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -6),
        ])
        build()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func build() {
        grid.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for keys in table ? KeyPanel.tableKeys : KeyPanel.textKeys {
            let row = UIStackView(arrangedSubviews: keys.map { k in
                // The last key goes back to the letters.
                if case .panel = k {
                    let b = k.button(filled: true, press: press)
                    b.configuration?.image = UIImage(systemName: "keyboard")
                    b.accessibilityLabel = "Keyboard"
                    return b
                }
                return k.button(filled: true, press: press)
            })
            row.spacing = 6
            row.distribution = .fillEqually
            grid.addArrangedSubview(row)
        }
    }
}
