import UIKit

/// A table you edit in place (model: Apple Notes). Tap a cell to type. Return goes to the next cell.
/// A handle above the column and a handle left of the row: a tap selects the column or row, a second tap opens the menu,
/// a drag moves it. The two dots on the selection make it larger (more rows or columns).
/// The view only changes its `model`. The editor screen writes the model back to the note as markdown.
final class TableEditor: UIView, UITextViewDelegate, UIEditMenuInteractionDelegate, UIContextMenuInteractionDelegate {
    /// Room above the grid for the column handle, and left of it for the row handle.
    static let top: CGFloat = 24, left: CGFloat = 20
    /// The table that has the keyboard now.
    static weak var active: TableEditor?

    private(set) var model: TableModel
    var onChange: ((TableEditor) -> Void)?
    var onLayout: ((TableEditor) -> Void)?
    var onDelete: ((TableEditor) -> Void)?

    private let styler: MarkdownStyler
    private var layout: TableView.Layout
    private let grid: TableView
    private let scroll = UIScrollView()
    private let field = UITextView()
    private let colHandle = Handle(), rowHandle = Handle()
    private var cell: (row: Int, col: Int)?
    /// The cell of the long press menu.
    private var menuCell: (row: Int, col: Int)?
    /// Mac: where a mouse drag started in the text of the cell.
    private var anchor: UITextPosition?
    /// Mac: the cell where a mouse drag started, and the block of cells the drag selected (Command-C copies it, Delete empties it).
    private var dragFrom: (row: Int, col: Int)?
    private var cells: (rows: ClosedRange<Int>, cols: ClosedRange<Int>)?
    private let shade = UIView()
    /// Whole rows or whole columns that are selected.
    private var selection: (rows: Bool, range: ClosedRange<Int>)?
    private let outline = UIView()
    private let dots = [Dot(), Dot()]
    /// A picture of the selection that follows the finger, and the line that shows where it goes.
    private var lift: UIView?
    private var liftStart = CGPoint.zero, dropIndex = 0
    /// The drag in progress and the timer that scrolls when the finger is near an edge.
    private weak var dragGesture: UIPanGestureRecognizer?
    private var dragTimer: CADisplayLink?
    private let marker = UIView()
    private lazy var editMenu = UIEditMenuInteraction(delegate: self)
    private lazy var bar = KeyboardBar(keys: [.cellLeft, .cellRight, .cellUp, .cellDown, .cellBreak, .bold, .italic, .code, .strike, .link].map(Key.cmd)) { [weak self] in self?.press($0) }

    var height: CGFloat { layout.size.height + TableEditor.top + 12 }

    /// The active cell in this view's coordinates.
    var activeRect: CGRect? { cell == nil ? nil : scroll.convert(field.frame, to: self) }

    init(model: TableModel, styler: MarkdownStyler, frame: CGRect) {
        self.model = model
        self.styler = styler
        layout = TableView.Layout(model, styler: styler)
        grid = TableView(layout: layout)
        super.init(frame: frame)
        scroll.frame = bounds.inset(by: UIEdgeInsets(top: 0, left: TableEditor.left, bottom: 0, right: 0)) // the row handle stays left of the scrolling grid
        scroll.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scroll.contentInsetAdjustmentBehavior = .never
        addSubview(scroll)
        scroll.addSubview(grid)
        grid.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        grid.addInteraction(UIContextMenuInteraction(delegate: self))
        if Platform.isMac {
            // Mac: a drag with the mouse selects text in a cell. It does not move the table sideways (two fingers and the wheel do that).
            scroll.panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
            grid.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dragged)))
        }

        field.delegate = self
        field.isScrollEnabled = false
        field.textContainerInset = UIEdgeInsets(top: TableView.Layout.pad.height - 1, left: TableView.Layout.pad.width - 1, bottom: 0, right: 0)
        field.textContainer.lineFragmentPadding = 0
        field.backgroundColor = Look.color(.background)
        field.layer.borderWidth = 2
        field.layer.borderColor = Look.color(.accent).cgColor
        field.returnKeyType = .next
        field.smartDashesType = .no
        field.smartQuotesType = .no
        field.inputAccessoryView = bar
        scroll.addSubview(field)
        outline.layer.borderWidth = 2
        outline.layer.borderColor = Look.color(.accent).cgColor
        outline.isUserInteractionEnabled = false
        marker.backgroundColor = Look.color(.accent)
        marker.isHidden = true
        shade.backgroundColor = Look.color(.accent).withAlphaComponent(0.18)
        shade.layer.borderWidth = 2
        shade.layer.borderColor = Look.color(.accent).cgColor
        shade.isUserInteractionEnabled = false
        scroll.addSubview(shade)
        scroll.addSubview(outline)
        scroll.addSubview(marker)
        rowHandle.accessibilityLabel = "Row"
        colHandle.accessibilityLabel = "Column"
        scroll.addSubview(colHandle)
        addSubview(rowHandle)
        for h in [colHandle, rowHandle] {
            h.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTapped)))
            h.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(handlePanned)))
        }
        for d in dots {
            d.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(dotPanned)))
            scroll.addSubview(d)
        }
        addInteraction(editMenu)
        isAccessibilityElement = false
        relayout()
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Layout

    private func rect(_ row: Int, _ col: Int) -> CGRect {
        CGRect(x: layout.colW[..<col].reduce(0, +), y: TableEditor.top + layout.rowH[..<row].reduce(0, +),
               width: layout.colW[col], height: layout.rowH[row])
    }

    private func relayout() {
        layout = TableView.Layout(model, styler: styler, raw: cell)
        grid.table = layout
        grid.frame.origin = CGPoint(x: 0, y: TableEditor.top)
        scroll.contentSize = CGSize(width: layout.size.width + 8, height: layout.size.height + TableEditor.top)
        field.isHidden = cell == nil
        if let c = cell { field.frame = rect(c.row, c.col).insetBy(dx: 0.5, dy: 0.5) }

        if let s = selection, s.range.upperBound >= (s.rows ? model.rows.count : model.cols) { selection = nil } // the table got smaller
        if let c = cells, c.rows.upperBound >= model.rows.count || c.cols.upperBound >= model.cols { cells = nil } // the table got smaller
        shade.isHidden = cells == nil
        if let c = cells { shade.frame = rect(c.rows.lowerBound, c.cols.lowerBound).union(rect(c.rows.upperBound, c.cols.upperBound)) }
        let sel = selectionRect
        outline.isHidden = sel == nil
        dots.forEach { $0.isHidden = sel == nil }
        colHandle.isHidden = selection.map { $0.rows } ?? (cell == nil)
        rowHandle.isHidden = selection.map { !$0.rows } ?? (cell == nil)
        if let s = selection, let sel {
            outline.frame = sel
            if s.rows {
                let x = min(sel.midX, scroll.contentOffset.x + scroll.bounds.width / 2)
                dots[0].center = CGPoint(x: x, y: sel.minY)
                dots[1].center = CGPoint(x: x, y: sel.maxY)
                rowHandle.show(CGRect(x: TableEditor.left - 16, y: sel.minY, width: 16, height: sel.height), selected: true, vertical: true)
            } else {
                dots[0].center = CGPoint(x: sel.minX, y: sel.midY)
                dots[1].center = CGPoint(x: sel.maxX, y: sel.midY)
                colHandle.show(CGRect(x: sel.minX, y: TableEditor.top - 16, width: sel.width, height: 16), selected: true, vertical: false)
            }
        } else if let c = cell {
            let r = rect(c.row, c.col)
            colHandle.show(CGRect(x: r.midX - 17, y: TableEditor.top / 2 - 9, width: 34, height: 18), selected: false, vertical: false)
            rowHandle.show(CGRect(x: TableEditor.left / 2 - 9, y: r.midY - 17, width: 18, height: 34), selected: false, vertical: true)
        }
    }

    /// The selected rows or columns, in the coordinates of the scrolling part.
    private var selectionRect: CGRect? {
        guard let s = selection else { return nil }
        let lo = s.range.lowerBound, hi = s.range.upperBound
        return s.rows ? rect(lo, 0).union(rect(hi, model.cols - 1)) : rect(0, lo).union(rect(model.rows.count - 1, hi))
    }

    // MARK: - Selection, drag and menu

    /// Starts and stops the timer for a drag. Call it first in each drag handler.
    private func autoScroll(for g: UIPanGestureRecognizer) {
        switch g.state {
        case .began:
            dragGesture = g
            dragTimer?.invalidate()
            dragTimer = CADisplayLink(target: self, selector: #selector(autoScrollStep))
            dragTimer?.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60)
            dragTimer?.add(to: .main, forMode: .common)
        case .ended, .cancelled, .failed:
            dragTimer?.invalidate()
            dragTimer = nil
        default: break
        }
    }

    /// The finger is near an edge: scroll a small step. Rows scroll the note. Columns scroll the table.
    /// A finger that does not move sends no events, thus the timer calls the drag handler again.
    @objc private func autoScrollStep() {
        guard let g = dragGesture, g.state == .changed, let s = selection else { return }
        var note = superview
        while let v = note, !(v is UIScrollView) { note = v.superview }
        guard let sv = s.rows ? note as? UIScrollView : scroll else { return }
        let inset = sv.adjustedContentInset, p = g.location(in: sv), zone: CGFloat = 50
        // `v` = finger, `lo...hi` = the part you can see, `o` = scroll position, `end` = the largest scroll position.
        func step(_ v: CGFloat, _ lo: CGFloat, _ hi: CGFloat, _ o: CGFloat, _ start: CGFloat, _ end: CGFloat) -> CGFloat {
            let depth = min(zone, max(0, v - (hi - zone))) - min(zone, max(0, lo + zone - v))
            return min(max(o + depth * 0.15, start), max(start, end)) // at most 7.5 points for each frame
        }
        var o = sv.contentOffset
        if s.rows {
            o.y = step(p.y, sv.bounds.minY + inset.top, sv.bounds.maxY - inset.bottom, o.y, -inset.top, sv.contentSize.height - sv.bounds.height + inset.bottom)
        } else {
            o.x = step(p.x, sv.bounds.minX, sv.bounds.maxX, o.x, 0, sv.contentSize.width - sv.bounds.width)
        }
        guard o != sv.contentOffset else { return }
        sv.contentOffset = o
        if g.view is Dot { dotPanned(g) } else { handlePanned(g) }
    }

    func clearSelection() {
        guard selection != nil || cells != nil else { return }
        selection = nil
        cells = nil
        relayout()
    }

    private func select(rows: Bool, _ range: ClosedRange<Int>) {
        cells = nil
        selection = (rows, range)
        if field.isFirstResponder { endCell() } else { relayout() } // the end of the cell edit does the layout
    }

    /// The row or column at a place in the grid (`v` = x or y).
    private func index(_ v: CGFloat, _ sizes: [CGFloat]) -> Int {
        var i = 0, end = sizes.first ?? 0
        while i < sizes.count - 1, v > end { i += 1; end += sizes[i] }
        return i
    }

    /// First tap: select the row or column. Tap on a selected handle: the menu.
    @objc private func handleTapped(_ g: UITapGestureRecognizer) {
        let rows = g.view === rowHandle
        if let s = selection, s.rows == rows, let v = g.view {
            let config = UIEditMenuConfiguration(identifier: nil, sourcePoint: v.convert(CGPoint(x: v.bounds.midX, y: v.bounds.minY), to: self))
            config.preferredArrowDirection = .down // the menu goes above the handle, not on the table
            editMenu.presentEditMenu(with: config)
        } else if let c = cell {
            select(rows: rows, rows ? c.row...c.row : c.col...c.col)
        }
    }

    /// Drag on a dot: more or fewer rows or columns.
    @objc private func dotPanned(_ g: UIPanGestureRecognizer) {
        autoScroll(for: g)
        guard let s = selection else { return }
        let p = g.location(in: grid)
        let i = s.rows ? index(p.y, layout.rowH) : index(p.x, layout.colW)
        let range = g.view === dots[0] ? min(i, s.range.upperBound)...s.range.upperBound : s.range.lowerBound...max(i, s.range.lowerBound)
        guard range != s.range else { return }
        selection = (s.rows, range)
        relayout()
    }

    /// Drag on a handle: moves the selected rows or columns.
    @objc private func handlePanned(_ g: UIPanGestureRecognizer) {
        autoScroll(for: g)
        let rows = g.view === rowHandle
        switch g.state {
        case .began:
            if selection?.rows != rows, let c = cell { select(rows: rows, rows ? c.row...c.row : c.col...c.col) }
            guard let s = selection, s.rows == rows, let r = selectionRect,
                  let picture = grid.resizableSnapshotView(from: scroll.convert(r, to: grid), afterScreenUpdates: false, withCapInsets: .zero) else { return }
            picture.frame = r
            picture.layer.borderWidth = 2
            picture.layer.borderColor = Look.color(.accent).cgColor
            picture.layer.shadowOpacity = 0.25
            picture.layer.shadowRadius = 6
            picture.alpha = 0.9
            scroll.addSubview(picture)
            lift = picture
            let f = g.location(in: scroll)
            liftStart = CGPoint(x: picture.center.x - f.x, y: picture.center.y - f.y) // from the finger to the middle of the picture
            dropIndex = s.range.lowerBound
            UISelectionFeedbackGenerator().selectionChanged()
        case .changed:
            guard let lift, let s = selection else { return }
            let f = g.location(in: scroll), p = g.location(in: grid)
            lift.center = rows ? CGPoint(x: lift.center.x, y: f.y + liftStart.y) : CGPoint(x: f.x + liftStart.x, y: lift.center.y)
            // The nearest border between two rows or columns.
            let sizes = rows ? layout.rowH : layout.colW, v = rows ? p.y : p.x
            var b = 0, edge: CGFloat = 0
            while b < sizes.count, v > edge + sizes[b] / 2 { edge += sizes[b]; b += 1 }
            if b != dropIndex { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
            dropIndex = b
            let stays = b >= s.range.lowerBound && b <= s.range.upperBound + 1
            marker.isHidden = stays
            marker.frame = rows ? CGRect(x: 0, y: TableEditor.top + edge - 1.5, width: layout.size.width, height: 3)
                                : CGRect(x: edge - 1.5, y: TableEditor.top, width: 3, height: layout.size.height)
        case .ended, .cancelled, .failed:
            guard let lift, let s = selection else { return }
            lift.removeFromSuperview()
            self.lift = nil
            marker.isHidden = true
            guard g.state == .ended else { return }
            let before = model
            selection = (rows, model.move(s.range, to: dropIndex, rows: rows))
            if model != before { onChange?(self) }
            relayout()
        default: break
        }
    }

    func editMenuInteraction(_ interaction: UIEditMenuInteraction, menuFor configuration: UIEditMenuConfiguration, suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard let s = selection else { return nil }
        let lo = s.range.lowerBound, hi = s.range.upperBound, n = s.range.count
        func item(_ title: String, _ symbol: String, delete: Bool = false, _ run: @escaping (TableEditor) -> Void) -> UIAction {
            UIAction(title: title, image: UIImage(systemName: symbol), attributes: delete ? .destructive : []) { [weak self] _ in if let self { run(self) } }
        }
        var items: [UIAction]
        if s.rows {
            items = [item("Add Row Above", "arrow.up.to.line") { $0.insert(.rowAbove, at: lo) },
                     item("Add Row Below", "arrow.down.to.line") { $0.insert(.rowBelow, at: hi) }]
            if n < model.rows.count { items.append(item(n == 1 ? "Delete Row" : "Delete \(n) Rows", "trash", delete: true) { $0.deleteSelection() }) }
        } else {
            items = [item("Add Column Before", "arrow.left.to.line") { $0.insert(.colLeft, at: lo) },
                     item("Add Column After", "arrow.right.to.line") { $0.insert(.colRight, at: hi) }]
            for (title, symbol, value) in [("Align Left", "text.alignleft", "l"), ("Align Center", "text.aligncenter", "lr"), ("Align Right", "text.alignright", "r")] {
                items.append(item(title, symbol) { e in
                    for c in lo...hi { e.model.align[c] = value }
                    e.onChange?(e)
                    e.relayout()
                })
            }
            if n < model.cols { items.append(item(n == 1 ? "Delete Column" : "Delete \(n) Columns", "trash", delete: true) { $0.deleteSelection() }) }
        }
        items.append(item("Delete Table", "trash", delete: true) { e in
            e.selection = nil
            e.onDelete?(e)
        })
        items.insert(item("Copy", "doc.on.doc") { $0.copy(nil) }, at: 0)
        if UIPasteboard.general.hasStrings { items.insert(pasteAction { $0.paste(nil) }, at: 1) }
        return UIMenu(children: items)
    }

    /// Long press on a cell while no keyboard is up: copy, add and delete for the row, the column and the table.
    /// Mac: a right click, always. There the note has the cursor almost all the time (the owner, 2026-12-07).
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation p: CGPoint) -> UIContextMenuConfiguration? {
        guard Platform.isMac || (cell == nil && (superview as? UITextView)?.isFirstResponder != true) else { return nil }
        let row = index(p.y, layout.rowH), col = index(p.x, layout.colW)
        guard row < model.rows.count, col < model.cols else { return nil }
        menuCell = (row, col)
        selection = nil
        relayout()
        let menus = cellMenu(row, col)
        return UIContextMenuConfiguration(actionProvider: { _ in UIMenu(children: menus) })
    }

    /// Mac: a right click in the cell that has the cursor shows the table commands below the text commands.
    func textView(_ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
        guard Platform.isMac, let c = cell else { return nil }
        return UIMenu(children: suggestedActions + cellMenu(c.row, c.col))
    }

    /// Mac: a drag with the mouse that stays in one cell selects text in that cell. A drag to a different cell selects a block of cells.
    @objc private func dragged(_ g: UIPanGestureRecognizer) {
        let p = g.location(in: grid), here = (row: index(p.y, layout.rowH), col: index(p.x, layout.colW))
        if g.state == .began {
            let t = g.translation(in: grid), start = CGPoint(x: p.x - t.x, y: p.y - t.y)
            let from = (row: index(start.y, layout.rowH), col: index(start.x, layout.colW))
            dragFrom = from
            focus(from.row, from.col)
            anchor = field.closestPosition(to: grid.convert(start, to: field))
        }
        guard let from = dragFrom else { return }
        if cells == nil, here == from {
            guard let a = anchor, let b = field.closestPosition(to: g.location(in: field)) else { return }
            field.selectedTextRange = field.compare(a, to: b) == .orderedDescending ? field.textRange(from: b, to: a) : field.textRange(from: a, to: b)
            return
        }
        if cell != nil { endCell() }
        cells = (min(from.row, here.row)...max(from.row, here.row), min(from.col, here.col)...max(from.col, here.col))
        becomeFirstResponder() // for Command-C and Delete
        relayout()
    }

    override var canBecomeFirstResponder: Bool { cells != nil }
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(copy(_:)) { return block != nil }
        if action == #selector(paste(_:)) { return block != nil && UIPasteboard.general.hasStrings }
        return super.canPerformAction(action, withSender: sender)
    }

    /// The cells that copy and paste work on: the block from a mouse drag, or the selected rows or columns.
    private var block: (rows: ClosedRange<Int>, cols: ClosedRange<Int>)? {
        if let cells { return cells }
        guard let s = selection else { return nil }
        return s.rows ? (s.range, 0...model.cols - 1) : (0...model.rows.count - 1, s.range)
    }

    /// The selected cells as text: a tab between cells, a new line between rows (a spreadsheet takes this).
    override func copy(_ sender: Any?) {
        guard let c = block else { return }
        UIPasteboard.general.string = c.rows.map { r in c.cols.map { model.rows[r][$0] }.joined(separator: "\t") }.joined(separator: "\n")
    }

    override func paste(_ sender: Any?) {
        if let b = block { paste(rows: b.rows, cols: b.cols) }
    }

    private func paste(rows: ClosedRange<Int>, cols: ClosedRange<Int>) {
        guard let text = UIPasteboard.general.string else { return }
        if cell != nil { endCell() }
        model.paste(text, rows: rows, cols: cols)
        changed()
    }

    /// The identifier `.paste` tells iOS that the user asked for the paste (no "Allow Paste" question).
    private func pasteAction(_ run: @escaping (TableEditor) -> Void) -> UIAction {
        UIAction(title: "Paste", image: UIImage(systemName: "doc.on.clipboard"), identifier: .paste) { [weak self] _ in if let self { run(self) } }
    }

    @objc private func emptyCells() {
        guard let c = cells else { return }
        for r in c.rows { for col in c.cols { model.rows[r][col] = "" } }
        changed()
    }

    private func cellMenu(_ row: Int, _ col: Int) -> [UIMenu] {
        // Each command works on a selection of one row or one column. A cell edit ends first: the command can move the cell.
        func on(rows: Bool, _ run: @escaping (TableEditor) -> Void) -> () -> Void {
            { [weak self] in
                guard let self else { return }
                if self.cell != nil { self.endCell() }
                self.selection = (rows, rows ? row...row : col...col)
                run(self)
            }
        }
        var copy = [menuAction("Copy Cell", "doc.on.doc") { [model] in UIPasteboard.general.string = model.rows[row][col] },
                    menuAction("Copy Table", "tablecells") { [model] in UIPasteboard.general.string = model.markdown().text }]
        if let c = cells, c.rows.contains(row), c.cols.contains(col) {
            copy = [menuAction("Copy Selected Cells", "doc.on.doc") { [weak self] in self?.copy(nil) },
                    menuAction("Empty Selected Cells", "eraser") { [weak self] in self?.emptyCells() }] + copy.suffix(1)
        }
        // The cell with the cursor has the paste of iOS in its own menu.
        if UIPasteboard.general.hasStrings, cell.map({ $0 == (row, col) }) != true {
            let b = block.flatMap { $0.rows.contains(row) && $0.cols.contains(col) ? $0 : nil } ?? (rows: row...row, cols: col...col)
            copy.append(pasteAction { $0.paste(rows: b.rows, cols: b.cols) })
        }
        let add = [menuAction("Add Row Above", "arrow.up.to.line", on(rows: true) { $0.insert(.rowAbove, at: row) }),
                   menuAction("Add Row Below", "arrow.down.to.line", on(rows: true) { $0.insert(.rowBelow, at: row) }),
                   menuAction("Add Column Before", "arrow.left.to.line", on(rows: false) { $0.insert(.colLeft, at: col) }),
                   menuAction("Add Column After", "arrow.right.to.line", on(rows: false) { $0.insert(.colRight, at: col) })]
        var delete: [UIAction] = []
        if model.rows.count > 1 { delete.append(menuAction("Delete Row", "trash", delete: true, on(rows: true) { $0.deleteSelection() })) }
        if model.cols > 1 { delete.append(menuAction("Delete Column", "trash", delete: true, on(rows: false) { $0.deleteSelection() })) }
        delete.append(menuAction("Delete Table", "trash", delete: true) { [weak self] in
            guard let self else { return }
            if self.cell != nil { self.endCell() }
            self.onDelete?(self)
        })
        return [copy, add, delete].map { UIMenu(options: .displayInline, children: $0) }
    }

    /// Only the cell lifts, not the whole table.
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration, highlightPreviewForItemWithIdentifier identifier: NSCopying) -> UITargetedPreview? {
        guard let c = menuCell, c.row < model.rows.count, c.col < model.cols else { return nil }
        return menuPreview(of: grid, rect: rect(c.row, c.col).offsetBy(dx: 0, dy: -TableEditor.top))
    }

    /// Adds one row or column next to the selection and selects the new one.
    private func insert(_ c: Command, at i: Int) {
        guard let s = selection else { return }
        var row = s.rows ? i : 0, col = s.rows ? 0 : i
        guard model.apply(c, row: &row, col: &col) else { return }
        selection = (s.rows, s.rows ? row...row : col...col)
        changed()
    }

    private func deleteSelection() {
        guard let s = selection else { return }
        model.delete(s.range, rows: s.rows)
        selection = nil
        changed()
    }

    /// First the note text, then the layout: the layout pass compares this table with the note.
    private func changed() {
        onChange?(self)
        relayout()
        onLayout?(self)
    }

    // MARK: - Cells

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        let p = g.location(in: grid)
        focus(index(p.y, layout.rowH), index(p.x, layout.colW))
        // Mac: the cursor goes where the click was, not to the end of the cell.
        if Platform.isMac, let at = field.closestPosition(to: g.location(in: field)) { field.selectedTextRange = field.textRange(from: at, to: at) }
    }

    func focus(_ row: Int, _ col: Int) {
        guard row < model.rows.count, col < model.cols else { return }
        cell = (row, col)
        selection = nil
        cells = nil
        TableEditor.active = self
        field.font = styler.theme.font(bold: row == 0)
        field.textColor = styler.theme.text
        field.textAlignment = model.align[col] == "lr" ? .center : model.align[col] == "r" ? .right : .left
        field.text = model.rows[row][col]
        relayout()
        field.becomeFirstResponder()
        scroll.scrollRectToVisible(field.frame.insetBy(dx: -8, dy: 0), animated: true)
        onLayout?(self)
    }

    /// The note changed from outside (undo, other device). Takes the new table when it is a different table.
    func load(_ new: TableModel) {
        guard new.trimmed != model.trimmed else { return }
        model = new
        if let c = cell {
            if c.row < model.rows.count, c.col < model.cols { field.text = model.rows[c.row][c.col] } else { cell = nil; endCell() }
        }
        relayout()
    }

    /// True while a cell gives up the keyboard. Then the note text must not take it.
    static var closing = false

    private func endCell() {
        TableEditor.closing = true
        field.resignFirstResponder()
        TableEditor.closing = false
    }

    private func run(_ c: Command) {
        guard case var (row, col)? = cell, model.apply(c, row: &row, col: &col) else { return }
        onChange?(self) // first the note text, then the focus: the layout pass compares this table with the note
        focus(row, col)
    }

    /// These change the text of the cell. The other commands change the table.
    private static let format: [Command] = [.bold, .italic, .code, .strike, .link, .cellBreak]

    /// Shortcuts for a physical keyboard while the cursor is in a cell: the table commands and the text formats.
    override var keyCommands: [UIKeyCommand]? {
        (cells == nil ? [] : [UIKeyCommand(input: "\u{8}", modifierFlags: [], action: #selector(emptyCells))])
            + Shortcut.current.filter { $0.table || TableEditor.format.contains($0.command) }.map { $0.keyCommand(#selector(shortcut)) }
    }

    @objc private func shortcut(_ k: UIKeyCommand) {
        if let c = Shortcut.command(of: k) { press(.cmd(c)) }
    }

    private func press(_ key: Key) {
        switch key {
        case .dismiss: endCell()
        case .cmd(let c):
            guard TableEditor.format.contains(c) else { return run(c) }
            guard let edit = EditorCommands.edit(c, in: field.text as NSString, selection: field.selectedRange) else { return }
            field.text = (field.text as NSString).replacingCharacters(in: edit.range, with: edit.text)
            field.selectedRange = edit.selection
            textViewDidChange(field)
        default: break
        }
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        // Paste of many cells (tabs or lines in the text): they go into this cell and the cells after it.
        let many = text.trimmingCharacters(in: .newlines)
        if text.count > 1, let cell, many.contains("\t") || many.contains("\n") {
            model.paste(many, rows: cell.row...cell.row, cols: cell.col...cell.col)
            onChange?(self)
            focus(cell.row, cell.col)
            return false
        }
        guard text == "\n" else { return true }
        run(.cellRight) // Return = next cell. After the last cell it adds a row.
        return false
    }

    func textViewDidChange(_ textView: UITextView) {
        guard let cell else { return }
        model.rows[cell.row][cell.col] = textView.text.replacingOccurrences(of: "\n", with: " ")
        relayout()
        onChange?(self)
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        cell = nil
        if TableEditor.active === self { TableEditor.active = nil }
        relayout()
        onLayout?(self)
    }
}

/// The small bar you tap or drag to select or move a row or a column.
private final class Handle: UIView {
    private let icon = UIImageView(image: UIImage(systemName: "ellipsis", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)))

    init() {
        super.init(frame: .zero)
        icon.contentMode = .center
        addSubview(icon)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ frame: CGRect, selected: Bool, vertical: Bool) {
        self.frame = frame
        backgroundColor = selected ? Look.color(.accent) : .tertiarySystemFill
        layer.cornerRadius = selected ? 4 : min(frame.width, frame.height) / 2
        icon.tintColor = selected ? .white : .secondaryLabel
        icon.transform = .identity
        icon.bounds.size = CGSize(width: 20, height: 12)
        icon.center = CGPoint(x: bounds.midX, y: bounds.midY)
        icon.transform = vertical ? CGAffineTransform(rotationAngle: .pi / 2) : .identity
        accessibilityHint = selected ? "Selected. Double tap for the menu. Drag to move." : "Double tap to select."
    }

    // Easier to hit than its small picture.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { bounds.insetBy(dx: -6, dy: -6).contains(point) }
}

/// A dot on the border of the selection. Drag it to select more rows or columns.
private final class Dot: UIView {
    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 30, height: 30))
        let dot = UIView(frame: CGRect(x: 10, y: 10, width: 10, height: 10))
        dot.backgroundColor = Look.color(.accent)
        dot.layer.cornerRadius = 5
        dot.isUserInteractionEnabled = false
        addSubview(dot)
        isAccessibilityElement = true
        accessibilityLabel = "Change selection"
    }
    required init?(coder: NSCoder) { fatalError() }
}
