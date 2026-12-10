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
            case .find: return ("magnifyingglass", "", "Find in Note")
            case .findReplace: return ("arrow.left.arrow.right", "", "Find and Replace")
            case .sidebar: return ("sidebar.left", "", "Show or Hide Sidebar")
            case .palette: return ("command", "", "Command Palette")
            case .recent: return ("clock", "", "Recent Notes")
            case .livePreview: return ("eye", "", "Live Preview On or Off")
            case .tableEditor: return ("tablecells", "", "Table Editor On or Off")
            case .readOnly: return ("lock", "", "Read Only On or Off")
            case .linkedTodos: return ("checklist", "", "Linked Checkboxes On or Off")
            case .bold: return ("bold", "", "Bold")
            case .italic: return ("italic", "", "Italic")
            case .strike: return ("strikethrough", "", "Strikethrough")
            case .code: return ("chevron.left.forwardslash.chevron.right", "", "Inline code")
            case .link: return ("link", "", "Link")
            case .photo: return ("photo", "", "Photo")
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
            case .cellBreak: return ("arrow.turn.down.left", "", "Line break in cell")
            }
        }
    }

    func button(filled: Bool, press: @escaping (Key) -> Void) -> UIButton {
        var config = filled ? UIButton.Configuration.gray() : UIButton.Configuration.plain()
        let (symbol, text, label) = look
        if let symbol, let image = UIImage(systemName: symbol) { config.image = image } else {
            config.attributedTitle = AttributedString(text.isEmpty ? label : text, attributes: AttributeContainer([.font: UIFont.preferredFont(forTextStyle: .footnote)]))
        }
        config.baseForegroundColor = Look.color(.text)
        config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)
        let b = UIButton(configuration: config, primaryAction: UIAction { _ in press(self) })
        b.accessibilityLabel = label
        return b
    }
}

/// A shortcut for a physical keyboard. One list: the editor makes its key commands from it and Settings shows it.
struct Shortcut {
    let input: String, flags: UIKeyModifierFlags, command: Command
    /// True = a table command. It works only while the cursor is in a table.
    var table = false

    static let all: [Shortcut] = [
        .init(input: "b", flags: .command, command: .bold),
        .init(input: "i", flags: .command, command: .italic),
        .init(input: "x", flags: [.command, .shift], command: .strike),
        .init(input: "e", flags: .command, command: .code),
        .init(input: "k", flags: .command, command: .link),
        .init(input: "h", flags: [.command, .alternate], command: .heading),
        .init(input: "7", flags: [.command, .shift], command: .numbered),
        .init(input: "8", flags: [.command, .shift], command: .bullet),
        .init(input: "9", flags: [.command, .shift], command: .todo),
        .init(input: "q", flags: [.command, .alternate], command: .quote),
        .init(input: "c", flags: [.command, .alternate], command: .codeBlock),
        .init(input: "t", flags: [.command, .alternate], command: .table),
        .init(input: "r", flags: [.command, .alternate], command: .rule),
        .init(input: "d", flags: [.command, .shift], command: .date),
        .init(input: "]", flags: .command, command: .indent),
        .init(input: "[", flags: .command, command: .outdent),
        .init(input: UIKeyCommand.inputUpArrow, flags: [.command, .alternate], command: .lineUp),
        .init(input: UIKeyCommand.inputDownArrow, flags: [.command, .alternate], command: .lineDown),
        // App (`app`). They work with no cursor in the note too.
        .init(input: "f", flags: .command, command: .find),
        .init(input: "f", flags: [.command, .alternate], command: .findReplace),
        .init(input: "s", flags: [.command, .alternate], command: .sidebar), // the same keys as in Apple Notes
        .init(input: "p", flags: [.command, .shift], command: .palette),
        .init(input: "o", flags: [.command, .shift], command: .recent),
        .init(input: "p", flags: [.command, .alternate], command: .livePreview),
        .init(input: "g", flags: [.command, .alternate], command: .tableEditor),
        .init(input: "e", flags: [.command, .alternate], command: .readOnly),
        .init(input: "x", flags: [.command, .alternate], command: .linkedTodos),
        // Table. Return also goes to the next cell (not in this list).
        .init(input: "\t", flags: [], command: .cellRight, table: true),
        .init(input: "\t", flags: .shift, command: .cellLeft, table: true),
        .init(input: UIKeyCommand.inputUpArrow, flags: .control, command: .cellUp, table: true),
        .init(input: UIKeyCommand.inputDownArrow, flags: .control, command: .cellDown, table: true),
        .init(input: "\r", flags: .alternate, command: .cellBreak, table: true),
        .init(input: UIKeyCommand.inputUpArrow, flags: [.control, .alternate], command: .rowAbove, table: true),
        .init(input: UIKeyCommand.inputDownArrow, flags: [.control, .alternate], command: .rowBelow, table: true),
        .init(input: UIKeyCommand.inputLeftArrow, flags: [.control, .alternate], command: .colLeft, table: true),
        .init(input: UIKeyCommand.inputRightArrow, flags: [.control, .alternate], command: .colRight, table: true),
        .init(input: UIKeyCommand.inputUpArrow, flags: [.control, .command], command: .rowUp, table: true),
        .init(input: UIKeyCommand.inputDownArrow, flags: [.control, .command], command: .rowDown, table: true),
        .init(input: UIKeyCommand.inputLeftArrow, flags: [.control, .command], command: .colMoveLeft, table: true),
        .init(input: UIKeyCommand.inputRightArrow, flags: [.control, .command], command: .colMoveRight, table: true),
        .init(input: UIKeyCommand.inputDelete, flags: [.control, .command], command: .deleteRow, table: true),
        .init(input: UIKeyCommand.inputDelete, flags: [.control, .alternate, .command], command: .deleteCol, table: true),
        .init(input: "l", flags: [.control, .command], command: .alignLeft, table: true),
        .init(input: "e", flags: [.control, .command], command: .alignCenter, table: true),
        .init(input: "r", flags: [.control, .command], command: .alignRight, table: true),
    ]

    /// Commands that are not text edits. The editor has them always, also with no cursor and in read only; `SidebarController` has the sidebar.
    static let app: Set<Command> = [.find, .findReplace, .sidebar, .palette, .recent, .livePreview, .tableEditor, .readOnly, .linkedTodos]
    /// The commands that turn a switch of Settings on and off, with the UserDefaults key of the switch.
    static let toggles: [Command: String] = [.livePreview: "livePreview", .tableEditor: "richTables", .readOnly: "readOnly", .linkedTodos: "linkedTodos"]

    /// The list with the user's changes from Settings. UserDefaults "shortcuts": command name to [modifier flags, key].
    static var current: [Shortcut] {
        let saved = UserDefaults.standard.dictionary(forKey: "shortcuts") as? [String: [String]] ?? [:]
        return all.map { s in
            guard let v = saved["\(s.command)"], v.count == 2, let raw = Int(v[0]) else { return s }
            return Shortcut(input: clean(v[1]), flags: UIKeyModifierFlags(rawValue: raw), command: s.command, table: s.table)
        }
    }

    /// Letters go to lower case. The names of special keys ("UIKeyInputRightArrow") keep their exact spelling:
    /// a key command and `keys` need it. Also repairs a name that was saved in lower case (bug of 2026-12-04).
    static func clean(_ input: String) -> String {
        let special = [UIKeyCommand.inputUpArrow, UIKeyCommand.inputDownArrow, UIKeyCommand.inputLeftArrow, UIKeyCommand.inputRightArrow,
                       UIKeyCommand.inputEscape, UIKeyCommand.inputHome, UIKeyCommand.inputEnd, UIKeyCommand.inputPageUp, UIKeyCommand.inputPageDown]
        return special.first { $0.lowercased() == input.lowercased() } ?? input.lowercased()
    }

    static func set(_ command: Command, input: String, flags: UIKeyModifierFlags) {
        var saved = UserDefaults.standard.dictionary(forKey: "shortcuts") ?? [:]
        saved["\(command)"] = [String(flags.rawValue), clean(input)]
        UserDefaults.standard.set(saved, forKey: "shortcuts")
    }

    static func reset() { UserDefaults.standard.removeObject(forKey: "shortcuts") }

    /// The key command for this shortcut. `command(of:)` reads the command back in the action.
    func keyCommand(_ action: Selector) -> UIKeyCommand {
        let k = UIKeyCommand(title: label, action: action, input: input, modifierFlags: flags, propertyList: "\(command)")
        k.wantsPriorityOverSystemBehavior = true // the text view has its own Command-B, Command-I and Tab
        return k
    }

    static func command(of k: UIKeyCommand) -> Command? {
        all.first { "\($0.command)" == k.propertyList as? String }?.command
    }

    var label: String { Key.cmd(command).look.label }

    /// The keys as Apple writes them, for example "⇧⌘X".
    var keys: String {
        let marks: [(UIKeyModifierFlags, String)] = [(.control, "⌃"), (.alternate, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let names = [UIKeyCommand.inputUpArrow: "↑", UIKeyCommand.inputDownArrow: "↓", UIKeyCommand.inputLeftArrow: "←", UIKeyCommand.inputRightArrow: "→",
                     UIKeyCommand.inputEscape: "Esc", UIKeyCommand.inputDelete: "⌫", " ": "Space", "\r": "↩", "\t": "⇥"]
        let name = names[input] ?? input.uppercased()
        return marks.filter { flags.contains($0.0) }.map(\.1).joined() + name
    }
}

/// The bar above the keyboard.
final class KeyboardBar: UIInputView {
    static let textKeys: [Key] = [.panel, .undo, .redo] + [.todo, .bullet, .numbered, .heading, .bold, .italic, .code, .link, .photo, .outdent, .indent].map(Key.cmd)

    init(keys: [Key] = KeyboardBar.textKeys, press: @escaping (Key) -> Void) {
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 46), inputViewStyle: .keyboard)
        autoresizingMask = .flexibleWidth
        backgroundColor = Look.color(.background) // with a physical keyboard the bar has no keyboard behind it; the note must not show through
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
        [.outdent, .indent, .link, .photo, .table, .rule, .date].map(Key.cmd),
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
