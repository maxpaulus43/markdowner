import UIKit

final class MDTextView: UITextView {
    var lastTouch = CGPoint.zero
    var onLayout: (() -> Void)?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        lastTouch = point
        return super.hitTest(point, with: event)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

/// Draws code backgrounds, quote bars and rules behind a paragraph.
final class DecoratedFragment: NSTextLayoutFragment {
    var decoration = Decoration.code

    private var containerWidth: CGFloat { textLayoutManager?.textContainer?.size.width ?? 0 }

    override var renderingSurfaceBounds: CGRect {
        super.renderingSurfaceBounds.union(CGRect(x: -layoutFragmentFrame.minX, y: 0, width: containerWidth, height: layoutFragmentFrame.height))
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        let x = point.x - layoutFragmentFrame.minX, h = layoutFragmentFrame.height
        let rect: CGRect, color: UIColor
        switch decoration {
        case .code: rect = CGRect(x: x, y: point.y, width: containerWidth, height: h); color = .secondarySystemBackground
        case .quote(let c): rect = CGRect(x: x + 5, y: point.y, width: 3, height: h); color = c
        case .rule: rect = CGRect(x: x + 5, y: point.y + h / 2, width: containerWidth - 10, height: 1); color = .separator
        }
        context.setFillColor(color.resolvedColor(with: .current).cgColor)
        context.fill(rect)
        super.draw(at: point, in: context)
    }
}

final class EditorViewController: UIViewController, UITextViewDelegate, NSTextLayoutManagerDelegate, NSTextStorageDelegate {
    private let file: NoteFile
    private let io = DispatchQueue(label: "note.io")
    private let textView = MDTextView(usingTextLayoutManager: true)
    private var styler = MarkdownStyler()
    private var host = BlockHost(styler: MarkdownStyler())
    private var doc = StyledDoc()
    private var shownSpans = Set<Int>()
    private var shownBlocks = Set<Int>()
    private var overlays: [String: UIView] = [:]
    private var overlayBlock: [String: Int] = [:]
    private var saveTimer: Timer?
    private var loaded = false
    private var conflictShown = false
    private var dirty: (range: NSRange, delta: Int)?
    private lazy var doneButton = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.textView.resignFirstResponder() })
    private lazy var tocButton: UIBarButtonItem = {
        let b = UIBarButtonItem(image: UIImage(systemName: "list.bullet.indent"), menu: UIMenu(title: "Contents", children: [
            UIDeferredMenuElement.uncached { [weak self] done in done(self?.tocActions() ?? []) }]))
        b.accessibilityLabel = "Table of contents"
        return b
    }()

    init(url: URL) {
        file = NoteFile(url: url)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Setup

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        title = file.url.deletingPathExtension().lastPathComponent
        navigationItem.largeTitleDisplayMode = .never
        let close = UIBarButtonItem(image: UIImage(systemName: "chevron.backward"), primaryAction: UIAction { [weak self] _ in self?.close() })
        close.accessibilityLabel = "Notes"
        navigationItem.leftBarButtonItem = close
        navigationItem.rightBarButtonItems = [tocButton]

        textView.delegate = self
        textView.isEditable = false // until the file is loaded
        textView.textLayoutManager?.delegate = self
        textView.textStorage.delegate = self
        textView.alwaysBounceVertical = true
        textView.keyboardDismissMode = .interactive
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 32, right: 12)
        textView.smartDashesType = .no
        textView.smartQuotesType = .no
        textView.backgroundColor = .systemBackground
        textView.onLayout = { [weak self] in self?.layoutOverlays() }
        textView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(textView)
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.topAnchor),
            textView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            textView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
        ])

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(checkDisk), name: UIApplication.willEnterForegroundNotification, object: nil)
        nc.addObserver(self, selector: #selector(saveNow), name: UIApplication.didEnterBackgroundNotification, object: nil)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitUserInterfaceStyle.self]) { (self: Self, _) in self.rebuild() }

        rebuild()
        io.async {
            let result = Result { try self.file.load() }
            DispatchQueue.main.async {
                switch result {
                case .success(let text): self.loaded = true; self.textView.isEditable = true; self.setText(text)
                case .failure(let error): self.fail(error)
                }
            }
        }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { _ in self.rebuild() }
    }

    /// New theme, new block views, full restyle. For font size, dark mode and rotation changes.
    private func rebuild() {
        let theme = Theme()
        styler = MarkdownStyler(theme: theme)
        host = BlockHost(styler: MarkdownStyler(theme: theme))
        host.baseURL = file.url.deletingLastPathComponent()
        host.onTap = { [weak self] view in self?.tapped(overlay: view) }
        host.onResize = { [weak self] key in self?.blockResized(key) }
        clearOverlays()
        restyle()
    }

    // MARK: - Styling

    private var blockWidth: CGFloat {
        let i = textView.textContainerInset
        return max(100, textView.bounds.width - i.left - i.right - textView.textContainer.lineFragmentPadding * 2)
    }

    private func setText(_ text: String) {
        let offset = textView.contentOffset
        textView.text = text
        dirty = nil
        restyle()
        textView.layoutIfNeeded()
        textView.contentOffset = offset
    }

    /// Full restyle, or only the blocks around `edit` when the styler can do that.
    private func restyle(edit: (range: NSRange, delta: Int)? = nil) {
        let storage = textView.textStorage
        var region = NSRange(location: 0, length: storage.length)
        if let edit, let r = styler.update(&doc, text: storage.string as NSString, edited: edit.range, delta: edit.delta) {
            region = r
        } else {
            doc = styler.style(textView.text)
        }
        shownSpans = Set(doc.spans.indices.filter { isRevealed(doc.spans[$0].reveal) })
        shownBlocks = Set(doc.blocks.indices.filter { isRevealed(doc.blocks[$0].range) })
        apply([region])
        layoutOverlays()
    }

    /// Collects character edits until `textViewDidChange` restyles them.
    func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorage.EditActions, range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters) else { return }
        guard let d = dirty else { dirty = (editedRange, delta); return }
        var end = NSMaxRange(d.range)
        if editedRange.location <= end { end = max(end + delta, editedRange.location) }
        let lo = min(d.range.location, editedRange.location), hi = max(end, NSMaxRange(editedRange))
        dirty = (NSRange(location: lo, length: hi - lo), d.delta + delta)
    }

    private func apply(_ ranges: [NSRange]) {
        let storage = textView.textStorage
        let all = NSRange(location: 0, length: storage.length)
        let width = blockWidth
        storage.beginEditing()
        for r in ranges {
            let clipped = NSIntersectionRange(r, all)
            guard clipped.length > 0 else { continue }
            doc.apply(to: storage, in: clipped, theme: styler.theme, revealed: isRevealed, blockHeight: { self.host.height(for: $0, width: width) })
        }
        storage.endEditing()
    }

    /// True when the cursor or selection touches the range. Only while editing.
    private func isRevealed(_ r: NSRange) -> Bool {
        guard textView.isFirstResponder else { return false }
        let sel = textView.selectedRange
        return sel.location <= NSMaxRange(r) && NSMaxRange(sel) >= r.location
    }

    /// Shows or hides markers for the spans and blocks the cursor entered or left.
    private func updateReveal() {
        guard doc.textLength == textView.textStorage.length else { return } // edit in progress, restyle follows
        let spans = Set(doc.spans.indices.filter { isRevealed(doc.spans[$0].reveal) })
        let blocks = Set(doc.blocks.indices.filter { isRevealed(doc.blocks[$0].range) })
        let changedSpans = spans.symmetricDifference(shownSpans), changedBlocks = blocks.symmetricDifference(shownBlocks)
        shownSpans = spans
        shownBlocks = blocks
        guard !changedSpans.isEmpty || !changedBlocks.isEmpty else { return }
        apply(changedSpans.map { doc.spans[$0].reveal } + changedBlocks.map { doc.blocks[$0].range })
        if !changedBlocks.isEmpty { layoutOverlays() }
    }

    // MARK: - Block overlays

    private func clearOverlays() {
        overlays.values.forEach { $0.removeFromSuperview() }
        overlays = [:]
    }

    private func layoutOverlays() {
        guard let tlm = textView.textLayoutManager, let tcm = tlm.textContentManager,
              doc.textLength == textView.textStorage.length else { return }
        let start = tcm.documentRange.location
        var visible = NSRange(location: 0, length: min(doc.textLength, 4000))
        if let v = tlm.textViewportLayoutController.viewportRange {
            let lo = tcm.offset(from: start, to: v.location), hi = tcm.offset(from: start, to: v.endLocation)
            visible = NSRange(location: max(0, lo - 1500), length: hi - lo + 3000)
        }
        var wanted = Set<String>(), seen: [String: Int] = [:]
        let inset = textView.textContainerInset, pad = textView.textContainer.lineFragmentPadding
        for (i, block) in doc.blocks.enumerated() {
            let n = seen[block.key, default: 0]
            seen[block.key] = n + 1
            guard !shownBlocks.contains(i), NSLocationInRange(block.range.location, visible),
                  let loc = tcm.location(start, offsetBy: block.range.location) else { continue }
            tlm.ensureLayout(for: NSTextRange(location: loc))
            guard let fragment = tlm.textLayoutFragment(for: loc) else { continue }
            let id = "\(block.key)#\(n)"
            wanted.insert(id)
            overlayBlock[id] = i
            let v = overlays[id] ?? host.view(for: block, width: blockWidth, traits: traitCollection)
            if v.superview == nil { textView.addSubview(v); overlays[id] = v }
            v.frame.origin = CGPoint(x: inset.left + pad, y: fragment.layoutFragmentFrame.minY + inset.top)
        }
        for (id, v) in overlays where !wanted.contains(id) {
            v.removeFromSuperview()
            overlays[id] = nil
        }
    }

    private func tapped(overlay: UIView) {
        guard let id = overlays.first(where: { $0.value === overlay })?.key, let i = overlayBlock[id], i < doc.blocks.count else { return }
        textView.becomeFirstResponder()
        textView.selectedRange = NSRange(location: doc.blocks[i].range.location, length: 0)
    }

    private func blockResized(_ key: String) {
        for (id, v) in overlays where id.hasPrefix(key + "#") {
            v.removeFromSuperview()
            overlays[id] = nil
        }
        guard doc.textLength == textView.textStorage.length else { return }
        apply(doc.blocks.filter { $0.key == key }.map(\.range))
        layoutOverlays()
    }

    func textLayoutManager(_ textLayoutManager: NSTextLayoutManager, textLayoutFragmentFor location: NSTextLocation, in textElement: NSTextElement) -> NSTextLayoutFragment {
        if let p = textElement as? NSTextParagraph, p.attributedString.length > 0,
           let d = p.attributedString.attribute(.mdDecoration, at: 0, effectiveRange: nil) as? Decoration {
            let f = DecoratedFragment(textElement: textElement, range: textElement.elementRange)
            f.decoration = d
            return f
        }
        return NSTextLayoutFragment(textElement: textElement, range: textElement.elementRange)
    }

    // MARK: - Text view delegate

    func textViewDidChange(_ textView: UITextView) {
        guard textView.markedTextRange == nil else { return }
        #if DEBUG
        let t = CACurrentMediaTime()
        #endif
        restyle(edit: dirty)
        dirty = nil
        #if DEBUG
        NSLog("MDPERF restyle after edit: %.1f ms for %d chars", (CACurrentMediaTime() - t) * 1000, doc.textLength)
        #endif
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in self?.save() }
    }

    func textViewDidChangeSelection(_ textView: UITextView) { updateReveal() }

    func textViewShouldBeginEditing(_ textView: UITextView) -> Bool {
        // In reading state, a tap on a link opens the link. It does not start editing.
        if let dest = link(at: self.textView.lastTouch) { open(dest); return false }
        return true
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        navigationItem.rightBarButtonItems = [doneButton, tocButton]
        updateReveal()
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        navigationItem.rightBarButtonItems = [tocButton]
        updateReveal()
    }

    // MARK: - Links and contents

    private func link(at point: CGPoint) -> String? {
        guard let pos = textView.closestPosition(to: point) else { return nil }
        let caret = textView.caretRect(for: pos)
        guard abs(caret.midY - point.y) < caret.height, abs(caret.minX - point.x) < 24 else { return nil }
        let i = textView.offset(from: textView.beginningOfDocument, to: pos)
        let storage = textView.textStorage
        for j in [i, i - 1] where j >= 0 && j < storage.length {
            if let dest = storage.attribute(.mdLink, at: j, effectiveRange: nil) as? String, !dest.isEmpty { return dest }
        }
        return nil
    }

    private func open(_ dest: String) {
        if dest.hasPrefix("#") {
            let slug = { (s: String) in
                s.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" || $0 == "_" }.replacingOccurrences(of: " ", with: "-")
            }
            if let h = doc.headings.first(where: { slug($0.title) == dest.dropFirst().lowercased() }) { scroll(to: h.location) }
        } else if let url = URL(string: dest), ["http", "https", "mailto"].contains(url.scheme ?? "") {
            UIApplication.shared.open(url)
        }
    }

    private func tocActions() -> [UIMenuElement] {
        if doc.headings.isEmpty { return [UIAction(title: "No headings", attributes: .disabled) { _ in }] }
        return doc.headings.map { h in
            UIAction(title: String(repeating: "\u{00A0}\u{00A0}\u{00A0}", count: h.level - 1) + h.title) { [weak self] _ in self?.scroll(to: h.location) }
        }
    }

    private func scroll(to location: Int) {
        guard let tlm = textView.textLayoutManager, let tcm = tlm.textContentManager,
              let loc = tcm.location(tcm.documentRange.location, offsetBy: location),
              let upTo = NSTextRange(location: tcm.documentRange.location, end: loc) else { return }
        tlm.ensureLayout(for: upTo)
        tlm.ensureLayout(for: NSTextRange(location: loc))
        guard let fragment = tlm.textLayoutFragment(for: loc) else { return }
        let top = textView.adjustedContentInset.top
        let maxY = max(-top, textView.contentSize.height - textView.bounds.height + textView.adjustedContentInset.bottom)
        let y = min(fragment.layoutFragmentFrame.minY + textView.textContainerInset.top - 8 - top, maxY)
        textView.setContentOffset(CGPoint(x: 0, y: y), animated: true)
    }

    // MARK: - Save and conflicts

    @objc private func saveNow() { save() }

    /// Leaves the editor, with any alert on top of it.
    private func leave() { navigationController?.presentingViewController?.dismiss(animated: true) }

    /// Back button. Saves first. Never traps the user when the drive is slow or the save fails.
    private func close() {
        textView.resignFirstResponder()
        var finished = false
        save(closing: true) { [weak self] ok in
            finished = true
            if ok { self?.leave() } // on a problem, the alert from `save` stays and offers a way out
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, !finished, self.presentedViewController == nil else { return }
            let alert = UIAlertController(title: "Still Saving", message: "The drive does not answer. Your last changes are not saved yet.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Keep Waiting", style: .cancel))
            alert.addAction(UIAlertAction(title: "Close Without Saving", style: .destructive) { _ in self.leave() })
            self.present(alert, animated: true)
        }
    }

    /// `then(true)` means the text is safe on disk.
    private func save(closing: Bool = false, then: ((Bool) -> Void)? = nil) {
        saveTimer?.invalidate()
        guard loaded else { then?(true); return } // never write before the first read worked
        guard !conflictShown else { then?(false); return }
        let text = textView.text ?? ""
        let task = UIApplication.shared.beginBackgroundTask()
        io.async {
            let result = Result { try self.file.save(text) }
            DispatchQueue.main.async {
                UIApplication.shared.endBackgroundTask(task)
                switch result {
                case .success(.saved): then?(true)
                case .success(.conflict(let disk)): self.presentConflict(disk); then?(false)
                case .failure(let error): self.fail(error, closing: closing); then?(false)
                }
            }
        }
    }

    /// Runs on resume. Finds changes from another device.
    @objc private func checkDisk() {
        guard loaded, !conflictShown else { return }
        let text = textView.text ?? ""
        io.async {
            let result = Result { try self.file.check(current: text) }
            DispatchQueue.main.async {
                switch result {
                case .success(.none): break
                case .success(.reload(let disk)): if self.textView.text == text { self.setText(disk) }
                case .success(.conflict(let disk)): self.presentConflict(disk)
                case .failure(let error): self.fail(error)
                }
            }
        }
    }

    private func presentConflict(_ disk: String) {
        guard !conflictShown, presentedViewController == nil else { return }
        conflictShown = true
        let alert = UIAlertController(title: "Note Changed on Another Device",
                                      message: "“\(file.url.lastPathComponent)” has changes here and changes from another device.", preferredStyle: .alert)
        func resolve(_ work: @escaping (String) throws -> Void, after: (() -> Void)? = nil) {
            let mine = textView.text ?? ""
            io.async {
                let result = Result { try work(mine) }
                DispatchQueue.main.async {
                    self.conflictShown = false
                    if case .failure(let error) = result { self.fail(error) } else { after?() }
                }
            }
        }
        alert.addAction(UIAlertAction(title: "Keep This Version", style: .default) { _ in
            resolve { try self.file.overwrite(with: $0) }
        })
        alert.addAction(UIAlertAction(title: "Keep Other Version", style: .default) { _ in
            resolve({ _ in self.file.accept(disk) }, after: { self.setText(disk) })
        })
        alert.addAction(UIAlertAction(title: "Keep Both", style: .default) { _ in
            resolve { try self.file.writeCopy(of: disk); try self.file.overwrite(with: $0) }
        })
        present(alert, animated: true)
    }

    private func fail(_ error: Error, closing: Bool = false) {
        NSLog("MDFILE error: %@", String(describing: error))
        if let shown = presentedViewController {
            guard closing else { return }
            shown.dismiss(animated: false) // the user wants to leave: show the way out now
        }
        let alert = UIAlertController(title: closing ? "Not Saved" : "File Problem", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: closing ? "Stay" : "OK", style: .cancel))
        if closing { alert.addAction(UIAlertAction(title: "Close Without Saving", style: .destructive) { _ in self.leave() }) }
        present(alert, animated: true)
    }
}
