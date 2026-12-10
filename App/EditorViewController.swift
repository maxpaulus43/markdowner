import UIKit
import SwiftUI
import QuickLook
import PhotosUI
import UniformTypeIdentifiers

final class MDTextView: UITextView {
    var lastTouch = CGPoint.zero
    var onLayout: (() -> Void)?
    /// Paste of a picture (the clipboard has a picture and no text).
    var onPastePicture: (() -> Void)?
    private var pictureOnly: Bool { isEditable && UIPasteboard.general.hasImages && !UIPasteboard.general.hasStrings }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), pictureOnly { return true }
        return super.canPerformAction(action, withSender: sender)
    }
    /// Paste of formatted text: the HTML of the clipboard. The editor makes markdown from it.
    var onPasteHTML: ((String) -> Void)?
    override func paste(_ sender: Any?) {
        if pictureOnly { return onPastePicture?() ?? () }
        if isEditable, let onPasteHTML, let data = UIPasteboard.general.data(forPasteboardType: UTType.html.identifier), let html = String(data: data, encoding: .utf8) {
            return onPasteHTML(html)
        }
        super.paste(sender)
    }
    /// The text of the clipboard with no formatting (Shift-Command-V, and "Paste and Match Style" of the Edit menu).
    func pastePlain() { if isEditable, UIPasteboard.general.hasStrings { super.paste(nil) } }
    override func pasteAndMatchStyle(_ sender: Any?) { pastePlain() }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        lastTouch = point
        return super.hitTest(point, with: event)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }

    /// Apple's find bar opened (true) or closed (false).
    var onFind: ((Bool) -> Void)?
    override func findInteraction(_ interaction: UIFindInteraction, didBegin session: UIFindSession) {
        super.findInteraction(interaction, didBegin: session)
        onFind?(true)
    }
    override func findInteraction(_ interaction: UIFindInteraction, didEnd session: UIFindSession) {
        super.findInteraction(interaction, didEnd: session)
        onFind?(false)
    }
}

/// Draws code backgrounds, quote bars, rules, list bullets and todo boxes for a paragraph.
final class DecoratedFragment: NSTextLayoutFragment {
    var decoration: Decoration?
    /// Character index in the paragraph, kind ("dot", "todo", "done") and font.
    var bullet: (index: Int, kind: String, font: UIFont)?
    /// Inline formulas: character index in the paragraph and the picture.
    var maths: [(index: Int, image: UIImage)] = []
    /// False while the cursor is in the rule and the user sees "---".
    var ruleVisible = true

    private var containerWidth: CGFloat { textLayoutManager?.textContainer?.size.width ?? 0 }

    override var renderingSurfaceBounds: CGRect {
        super.renderingSurfaceBounds.union(CGRect(x: -layoutFragmentFrame.minX, y: 0, width: containerWidth, height: layoutFragmentFrame.height))
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        let x = point.x - layoutFragmentFrame.minX, h = layoutFragmentFrame.height
        var rect = CGRect.zero, color = UIColor.clear
        switch decoration {
        case .code: rect = CGRect(x: x, y: point.y, width: containerWidth, height: h); color = Look.codeFill
        case .quote(let c): rect = CGRect(x: x + 5, y: point.y, width: 3, height: h); color = c
        case .rule: if ruleVisible { rect = CGRect(x: x + 5, y: point.y + h / 2 - 1, width: containerWidth - 10, height: 2); color = .systemGray3 }
        case nil: break
        }
        context.setFillColor(color.resolvedColor(with: .current).cgColor)
        // On whole pixels: the code fill is not opaque (`Look.codeFill`), so two paragraphs that overlap by a part of a pixel give a line.
        var d = context.convertToDeviceSpace(rect).standardized
        let top = d.minY.rounded(), bottom = d.maxY.rounded()
        d.origin.y = top; d.size.height = bottom - top
        context.fill(context.convertToUserSpace(d))
        super.draw(at: point, in: context)

        for m in maths {
            guard let line = textLineFragments.first(where: { NSLocationInRange(m.index, $0.characterRange) }) else { continue }
            let box = line.typographicBounds, baseline = point.y + box.minY + line.glyphOrigin.y
            UIGraphicsPushContext(context)
            m.image.withTintColor(Look.color(.text).resolvedColor(with: .current), renderingMode: .alwaysOriginal)
                .draw(at: CGPoint(x: point.x + box.minX + line.locationForCharacter(at: m.index).x,
                                  y: baseline - m.image.size.height + (m.image.baselineOffsetFromBottom ?? 0)))
            UIGraphicsPopContext()
        }
        guard let b = bullet, let line = textLineFragments.first(where: { NSLocationInRange(b.index, $0.characterRange) }) else { return }
        let box = line.typographicBounds
        let left = point.x + box.minX + line.locationForCharacter(at: b.index).x
        UIGraphicsPushContext(context)
        if b.kind == "dot" {
            // 1.5 times the text size (the owner, 2026-12-09), with its middle where the middle of a normal dot is.
            let big = b.font.withSize(b.font.pointSize * 1.5)
            let dot = "•" as NSString, attrs: [NSAttributedString.Key: Any] = [.font: big, .foregroundColor: Look.color(.text)]
            let grow = (dot.size(withAttributes: attrs).width - dot.size(withAttributes: [.font: b.font]).width) / 2
            dot.draw(at: CGPoint(x: left - grow, y: point.y + box.minY + (box.height - big.lineHeight) / 2), withAttributes: attrs)
        } else if let image = UIImage(systemName: b.kind == "done" ? "checkmark.circle.fill" : "circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: b.font.pointSize * 1.35)) {
            let tint = (b.kind == "done" ? Look.color(.accent) : .secondaryLabel).resolvedColor(with: .current)
            image.withTintColor(tint, renderingMode: .alwaysOriginal).draw(at: CGPoint(x: left, y: point.y + box.minY + (box.height - image.size.height) / 2))
        }
        UIGraphicsPopContext()
    }
}

final class EditorViewController: UIViewController, UITextViewDelegate, NSTextLayoutManagerDelegate, NSTextStorageDelegate,
                                  UIGestureRecognizerDelegate, QLPreviewControllerDataSource, UIContextMenuInteractionDelegate, PHPickerViewControllerDelegate {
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
    /// True while the find bar is open: the note shows as raw text (as with Live Preview off).
    private var finding = false
    private var conflictShown = false
    private var dirty: (range: NSRange, delta: Int)?
    private var textSettings = Settings.textSignature
    private var previewURL: URL?
    /// The link of the long press menu.
    private var menuLink = NSRange()
    private var lastSelection = NSRange()
    private lazy var bar = KeyboardBar { [weak self] in self?.press($0) }
    private lazy var panel = KeyPanel { [weak self] in self?.press($0) }
    private lazy var settingsButton: UIBarButtonItem = {
        let b = UIBarButtonItem(image: UIImage(systemName: "gearshape"), primaryAction: UIAction { [weak self] _ in if let self { Settings.present(from: self) } })
        b.accessibilityLabel = "Settings"
        return b
    }()
    private lazy var doneButton = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.textView.resignFirstResponder() })
    /// The buttons at the top right. While the note has the keyboard, Done takes the place of Settings.
    /// Mac: no Done button (the owner: it looks like a second mode). Settings stays.
    private func showButtons() {
        navigationItem.rightBarButtonItems = [textView.isFirstResponder && !Platform.isMac ? doneButton : settingsButton, tocButton, shareButton]
    }
    private lazy var tocButton: UIBarButtonItem = {
        let b = UIBarButtonItem(image: UIImage(systemName: "list.bullet.indent"), menu: UIMenu(title: "Contents", children: [
            UIDeferredMenuElement.uncached { [weak self] done in
                var find = [UIAction(title: "Find in Note", image: UIImage(systemName: "magnifyingglass")) { _ in self?.find(replace: false) }]
                if !Settings.readOnly { find.append(UIAction(title: "Find and Replace", image: UIImage(systemName: "arrow.left.arrow.right")) { _ in self?.find(replace: true) }) }
                find.append(UIAction(title: "Command Palette", image: UIImage(systemName: "command")) { _ in self?.showPalette() })
                find.append(UIAction(title: "Recent Notes", image: UIImage(systemName: "clock")) { _ in self?.showRecent() })
                done([UIMenu(options: .displayInline, children: find)] + (self?.tocActions() ?? []))
            }]))
        b.accessibilityLabel = "Table of contents"
        return b
    }()

    private lazy var shareButton: UIBarButtonItem = {
        let b = UIBarButtonItem(image: UIImage(systemName: "square.and.arrow.up"), menu: UIMenu(title: "Export", children: [
            UIAction(title: "PDF", image: UIImage(systemName: "doc.richtext")) { [weak self] _ in self?.export("pdf") },
            UIAction(title: "HTML", image: UIImage(systemName: "chevron.left.forwardslash.chevron.right")) { [weak self] _ in self?.export("html") },
            UIAction(title: "Markdown", image: UIImage(systemName: "doc.plaintext")) { [weak self] _ in self?.export("md") },
            UIAction(title: "EPUB", image: UIImage(systemName: "book")) { [weak self] _ in self?.export("epub") },
            UIMenu(options: .displayInline, children: [
                UIAction(title: "Copy as Image", image: UIImage(systemName: "photo")) { [weak self] _ in self?.copyNote(image: true) },
                UIAction(title: "Copy as Rich Text", image: UIImage(systemName: "textformat")) { [weak self] _ in self?.copyNote(image: false) }]),
            UIDeferredMenuElement.uncached { [weak self] done in
                guard let self, self.loaded else { return done([]) }
                let on = Pinned.isPinned(self.url)
                done([UIMenu(options: .displayInline, children: [
                    UIAction(title: on ? "Remove from Widget" : "Show in Widget", image: UIImage(systemName: on ? "pin.slash" : "pin")) { _ in self.pin(!on) }])])
            }]))
        b.accessibilityLabel = "Export"
        return b
    }()

    /// Makes the file in the temporary folder, then shows Apple's share sheet (save to Files, print, send).
    private func export(_ type: String, to folder: URL = FileManager.default.temporaryDirectory, share: Bool = true) {
        let text = textView.text ?? "", url = folder.appendingPathComponent((title ?? "Note") + "." + type)
        let finish = { [weak self] (data: Data?) in
            self?.shareButton.isEnabled = true
            guard let data, (try? data.write(to: url)) != nil else { self?.exportFailed("make the \(type.uppercased()) file"); return }
            if share { self?.share([url]) }
        }
        if type == "md" { return finish(Data(text.utf8)) }
        shareButton.isEnabled = false // the work can take a second for a large note
        if type == "epub" { return Export.epub(markdown: text, title: title ?? "Note", baseURL: file.url.deletingLastPathComponent(), done: finish) }
        Export.html(markdown: text, title: title ?? "Note", baseURL: file.url.deletingLastPathComponent()) { html in
            guard let html, type == "pdf" else { return finish(html.map { Data($0.utf8) }) }
            Export.pdf(html: html, done: finish)
        }
    }

    private func exportFailed(_ what: String) {
        let alert = UIAlertController(title: "Export Failed", message: "The app could not \(what).", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    /// Puts the note on the clipboard: one long picture, or formatted text (HTML). `to`: a debug run writes the picture there.
    private func copyNote(image: Bool, to folder: URL? = nil) {
        let text = textView.text ?? ""
        shareButton.isEnabled = false
        Export.html(markdown: text, title: title ?? "Note", baseURL: file.url.deletingLastPathComponent()) { [weak self] html in
            let finish = { (ok: Bool) in
                self?.shareButton.isEnabled = true
                if ok { UINotificationFeedbackGenerator().notificationOccurred(.success) } else { self?.exportFailed("copy the note") }
            }
            guard let html else { return finish(false) }
            guard image else { UIPasteboard.general.setItems([Export.rich(html: html, markdown: text)]); return finish(true) }
            Export.image(html: html) { picture in
                if let folder { try? picture?.pngData()?.write(to: folder.appendingPathComponent("note.png")) } else { UIPasteboard.general.image = picture }
                finish(picture != nil)
            }
        }
    }

    /// Apple's share sheet. An iPad needs a place for the sheet to point at.
    private func share(_ items: [Any]) {
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.maxX - 60, y: view.safeAreaInsets.top, width: 1, height: 1)
        present(sheet, animated: true)
    }

    init(url: URL) {
        file = NoteFile(url: url)
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Setup

    private var keyboardEnd: CGRect? // screen coordinates

    @objc private func keyboardMoved(_ n: Notification) {
        keyboardEnd = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue
        view.setNeedsLayout()
    }

    /// With a physical keyboard the bar sits alone at the bottom, on top of the text view:
    /// the keyboard layout guide does not move for it (seen on an iPad, 2026-12-04). Give the text room to scroll clear of the bar.
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // A wide window (iPad, Mac): the text stays a column in the middle. Long lines are hard to read.
        // The sidebar lies on top of the left part of the note. The safe area tells how much.
        let safe = textView.safeAreaInsets
        let side = max(12, ((textView.bounds.width - safe.left - safe.right - 760 * Settings.textScale) / 2).rounded())
        if textView.textContainerInset.left != side + safe.left || textView.textContainerInset.right != side + safe.right {
            textView.textContainerInset.left = side + safe.left
            textView.textContainerInset.right = side + safe.right
            placeOverlays()
        }
        guard let end = keyboardEnd, let screen = view.window?.windowScene?.screen else { return }
        let overlap = max(0, textView.frame.maxY - view.convert(end, from: screen.coordinateSpace).minY)
        if textView.contentInset.bottom != overlap {
            textView.contentInset.bottom = overlap
            textView.verticalScrollIndicatorInsets.bottom = overlap
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = file.url.deletingPathExtension().lastPathComponent
        navigationItem.largeTitleDisplayMode = .never
        let close = UIBarButtonItem(image: UIImage(systemName: "chevron.backward"), primaryAction: UIAction { [weak self] _ in self?.close() })
        close.accessibilityLabel = "Notes"
        // In the sidebar layout the list is the way back. A note opened from a link keeps its back button.
        let inSidebar = splitViewController is SidebarController && navigationController?.viewControllers.first === self
        if !inSidebar { navigationItem.leftBarButtonItem = close }
        showButtons()

        // Swipe from the left edge = back button.
        let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(edgeSwipe))
        edge.edges = .left
        if !inSidebar {
            view.addGestureRecognizer(edge)
            textView.panGestureRecognizer.require(toFail: edge)
        }
        let tap = UITapGestureRecognizer(target: self, action: #selector(tappedText))
        tap.delegate = self
        textView.addGestureRecognizer(tap)
        if Platform.isMac { textView.addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hovered))) }
        textView.addInteraction(UIContextMenuInteraction(delegate: self)) // long press on a link
        // Mac: a drag with the mouse selects text. It does not move the page. The scroll with two fingers and the wheel stay.
        if Platform.isMac { textView.panGestureRecognizer.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)] }
        textView.inputAccessoryView = bar

        textView.delegate = self
        textView.isEditable = false // until the file is loaded
        textView.textLayoutManager?.delegate = self
        textView.textStorage.delegate = self
        textView.alwaysBounceVertical = true
        textView.keyboardDismissMode = .interactive
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 32, right: 12)
        textView.smartDashesType = .no
        textView.smartQuotesType = .no
        textView.isFindInteractionEnabled = true // Apple's find bar; `find(replace:)` opens it
        textView.onFind = { [weak self] on in
            guard let self, self.finding != on, Settings.livePreview else { return }
            self.finding = on
            self.rebuild()
            self.placeOverlays()
        }
        textView.onLayout = { [weak self] in self?.layoutOverlays() }
        textView.onPastePicture = { [weak self] in self?.pastePicture() }
        textView.onPasteHTML = { [weak self] in self?.pasteHTML($0) }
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
        nc.addObserver(self, selector: #selector(keyboardMoved), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        nc.addObserver(self, selector: #selector(checkDisk), name: Pinned.changed, object: nil)
        nc.addObserver(self, selector: #selector(settingsChanged), name: UserDefaults.didChangeNotification, object: nil)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitUserInterfaceStyle.self]) { (self: Self, _) in self.rebuild() }

        rebuild()
        // A slow file (iCloud download, network drive) shows a spinner. A fast one shows no flash.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            if let self, !self.loaded, self.presentedViewController == nil { self.contentUnavailableConfiguration = UIContentUnavailableConfiguration.loading() }
        }
        io.async {
            let result = Result { try self.file.load() }
            if case .success(let text) = result {
                Pinned.remember(self.file.url, text: text) // the widget can show it
                UserDefaults.standard.set(self.file.url.standardizedFileURL.path, forKey: "lastNote") // the next start opens it (`SceneDelegate`)
            }
            DispatchQueue.main.async {
                self.contentUnavailableConfiguration = nil
                switch result {
                case .success(let text):
                    self.loaded = true; self.applyReadOnly(); self.setText(text)
                    #if DEBUG
                    // For proof and tests: -exportPath /folder writes the HTML, the EPUB, the PDF and the picture there. -copyRich YES copies the note as rich text.
                    if let path = UserDefaults.standard.string(forKey: "exportPath") {
                        for type in ["html", "epub", "pdf"] { self.export(type, to: URL(fileURLWithPath: path), share: false) }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.copyNote(image: true, to: URL(fileURLWithPath: path)) } // one web view job at a time: after the PDF
                    }
                    if UserDefaults.standard.bool(forKey: "copyRich") { self.copyNote(image: false) }
                    #endif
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
        Look.reload()
        var theme = Theme()
        // The find bar marks hits on the raw text. Tables, code, pictures and diagrams cover that text, so all is raw while the bar is open.
        if finding { theme.livePreview = false; theme.richTables = false }
        view.backgroundColor = Look.color(.background)
        textView.backgroundColor = Look.color(.background)
        Look.paint(navigationController?.navigationBar)
        bar.backgroundColor = Look.color(.background)
        panel.backgroundColor = Look.color(.background)
        styler = MarkdownStyler(theme: theme)
        host = BlockHost(styler: MarkdownStyler(theme: theme))
        host.baseURL = file.url.deletingLastPathComponent()
        host.onTap = { [weak self] view in self?.tapped(overlay: view) }
        host.onResize = { [weak self] key in self?.blockResized(key) }
        host.onMath = { [weak self] tex in
            guard let self, self.doc.textLength == self.textView.textStorage.length else { return }
            self.apply(self.doc.spans.filter { $0.math == tex }.map(\.reveal))
            self.placeOverlays()
            // Tables with this formula in a cell draw again. Not the table that is edited now: it draws again by itself.
            let tables = self.doc.blocks.filter { if case .table(let m) = $0.kind { return m.rows.contains { $0.contains { $0.contains(tex) } } } else { return false } }
            guard !tables.isEmpty else { return }
            for (id, v) in self.overlays where (v is TableEditor && v !== TableEditor.active) || tables.contains(where: { id.hasPrefix($0.key + "#") }) {
                v.removeFromSuperview()
                self.overlays[id] = nil
            }
            self.apply(tables.map(\.range))
            self.placeOverlays()
        }
        host.onTableChange = { [weak self] in self?.tableChanged($0) }
        host.onTableLayout = { [weak self] in self?.tableLayoutChanged($0) }
        host.onShare = { [weak self] in self?.share($0) }
        host.onDelete = { [weak self] view in
            guard let self, let block = self.block(of: view) else { return }
            // Whole lines: the indent before the block and the line end after it go too.
            let lines = block.inline ? block.range : (self.textView.textStorage.string as NSString).lineRange(for: block.range)
            self.perform(Edit(range: lines, text: "", selection: NSRange(location: lines.location, length: 0)))
        }
        host.onPreview = { [weak self] url in
            guard let self else { return }
            self.previewURL = url
            let viewer = QLPreviewController()
            viewer.dataSource = self
            // In a navigation controller: alone, the viewer starts with a black background and no buttons.
            viewer.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
            self.present(UINavigationController(rootViewController: viewer), animated: true)
        }
        clearOverlays()
        restyle()
    }

    /// Read only: no typing, no keyboard, no command bar. Select and copy still work.
    private func applyReadOnly() {
        textView.isEditable = !Settings.readOnly
        textView.inputAccessoryView = Settings.readOnly ? nil : bar
        if Settings.readOnly { textView.resignFirstResponder() }
        showButtons()
    }

    @objc private func settingsChanged() {
        DispatchQueue.main.async {
            guard Settings.textSignature != self.textSettings else { return }
            self.textSettings = Settings.textSignature
            if self.loaded { self.applyReadOnly() }
            self.rebuild()
        }
    }

    @objc private func edgeSwipe(_ g: UIScreenEdgePanGestureRecognizer) {
        if g.state == .ended, g.translation(in: view).x > 50 { close() }
    }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { previewURL == nil ? 0 : 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { previewURL! as NSURL }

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
        shownBlocks = Set(doc.blocks.indices.filter { isRevealed(doc.blocks[$0]) })
        apply([region])
        placeOverlays()
    }

    /// After a text or style change: let the text view finish its layout first, then put the block views in place.
    private func placeOverlays() {
        textView.layoutIfNeeded()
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
            var clipped = NSIntersectionRange(r, all)
            guard clipped.length > 0 else { continue }
            // Whole lines: a picture in a line with text adds its room to the paragraph style of the line. A part of the line would add it a second time.
            clipped = (storage.string as NSString).lineRange(for: clipped)
            doc.apply(to: storage, in: clipped, theme: styler.theme, revealed: isRevealed, blockRevealed: isRevealed,
                      mathImage: { self.host.math($0, display: false) },
                      blockHeight: { self.host.height(for: $0, width: width) })
        }
        storage.endEditing()
    }

    /// True when the cursor or selection touches the range. Only while editing.
    private func isRevealed(_ r: NSRange) -> Bool {
        guard styler.theme.livePreview else { return true } // live preview off: all raw
        guard textView.isFirstResponder, !Settings.readOnly else { return false }
        let sel = textView.selectedRange
        return sel.location <= NSMaxRange(r) && NSMaxRange(sel) >= r.location
    }

    /// A table with the table editor never becomes raw text.
    private func isRevealed(_ block: Block) -> Bool {
        if host.richTables, case .table = block.kind { return false }
        return isRevealed(block.range)
    }

    /// Shows or hides markers for the spans and blocks the cursor entered or left.
    private func updateReveal() {
        guard doc.textLength == textView.textStorage.length else { return } // edit in progress, restyle follows
        let spans = Set(doc.spans.indices.filter { isRevealed(doc.spans[$0].reveal) })
        let blocks = Set(doc.blocks.indices.filter { isRevealed(doc.blocks[$0]) })
        let changedSpans = spans.symmetricDifference(shownSpans), changedBlocks = blocks.symmetricDifference(shownBlocks)
        shownSpans = spans
        shownBlocks = blocks
        guard !changedSpans.isEmpty || !changedBlocks.isEmpty else { return }
        apply(changedSpans.map { doc.spans[$0].reveal } + changedBlocks.map { doc.blocks[$0].range })
        placeOverlays()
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
        var below: [CGFloat: CGFloat] = [:] // the height of the pictures that are below a line already, by the top of the line
        let inset = textView.textContainerInset, pad = textView.textContainer.lineFragmentPadding
        for (i, block) in doc.blocks.enumerated() {
            // A table in the table editor keeps its view while its text changes: the id is its position, not its text.
            var key = block.key, table: TableModel?
            if host.richTables, case .table(let data) = block.kind { key = "table"; table = data }
            let n = seen[key, default: 0]
            seen[key] = n + 1
            guard !shownBlocks.contains(i), NSLocationInRange(block.range.location, visible),
                  let loc = tcm.location(start, offsetBy: block.range.location) else { continue }
            tlm.ensureLayout(for: NSTextRange(location: loc))
            guard let fragment = tlm.textLayoutFragment(for: loc) else { continue }
            let id = "\(key)#\(n)"
            wanted.insert(id)
            overlayBlock[id] = i
            let v = overlays[id] ?? host.view(for: block, width: blockWidth, traits: traitCollection)
            if v.superview == nil { textView.addSubview(v); overlays[id] = v }
            if let table, let editor = v as? TableEditor {
                editor.load(table)
                editor.frame.size.height = host.height(for: block, width: blockWidth)
            }
            var y = fragment.layoutFragmentFrame.minY
            if block.inline {
                // Below the text of its line. A second picture of the same line goes below the first.
                let top = y
                y += (fragment.textLineFragments.last?.typographicBounds.maxY ?? 0) + below[top, default: 0]
                below[top, default: 0] += v.frame.height
            }
            v.frame.origin = CGPoint(x: inset.left + pad, y: y + inset.top)
        }
        for (id, v) in overlays where !wanted.contains(id) {
            v.removeFromSuperview()
            overlays[id] = nil
        }
    }

    private func tapped(overlay: UIView) {
        guard !Settings.readOnly, let id = overlays.first(where: { $0.value === overlay })?.key, let i = overlayBlock[id], i < doc.blocks.count else { return }
        textView.becomeFirstResponder()
        textView.selectedRange = NSRange(location: doc.blocks[i].range.location, length: 0)
    }

    // MARK: - Table editor

    private func block(of view: UIView) -> Block? {
        guard let id = overlays.first(where: { $0.value === view })?.key, let i = overlayBlock[id], i < doc.blocks.count,
              doc.textLength == textView.textStorage.length else { return nil }
        return doc.blocks[i]
    }

    /// Writes the table back to the note. Each line keeps the indent or quote mark of the first line.
    private func tableChanged(_ editor: TableEditor) {
        guard let block = block(of: editor) else { return }
        let ns = textView.textStorage.string as NSString
        let lineStart = ns.lineRange(for: NSRange(location: block.range.location, length: 0)).location
        let prefix = ns.substring(with: NSRange(location: lineStart, length: block.range.location - lineStart))
        let text = editor.model.markdown().text.replacingOccurrences(of: "\n", with: "\n" + prefix)
        guard text != ns.substring(with: block.range) else { return }
        perform(Edit(range: block.range, text: text, selection: NSRange(location: block.range.location, length: 0)))
    }

    /// The table got a new height or a new active cell. Gives it the room and scrolls the cell into view.
    private func tableLayoutChanged(_ editor: TableEditor) {
        guard let block = block(of: editor) else { return }
        apply([block.range])
        placeOverlays()
        if let r = editor.activeRect {
            let y = editor.convert(r, to: textView).insetBy(dx: 0, dy: -40)
            textView.scrollRectToVisible(CGRect(x: 0, y: y.minY, width: 1, height: y.height), animated: true)
        }
    }

    /// The table editor for the table at this place in the text.
    private func tableEditor(at location: Int) -> TableEditor? {
        overlays.first { id, v in v is TableEditor && overlayBlock[id].map { $0 < doc.blocks.count && NSLocationInRange(location, doc.blocks[$0].range) } == true }?.value as? TableEditor
    }

    private func blockResized(_ key: String) {
        for (id, v) in overlays where id.hasPrefix(key + "#") {
            v.removeFromSuperview()
            overlays[id] = nil
        }
        guard doc.textLength == textView.textStorage.length else { return }
        apply(doc.blocks.filter { $0.key == key }.map(\.range))
        placeOverlays()
    }

    func textLayoutManager(_ textLayoutManager: NSTextLayoutManager, textLayoutFragmentFor location: NSTextLocation, in textElement: NSTextElement) -> NSTextLayoutFragment {
        if let s = (textElement as? NSTextParagraph)?.attributedString, s.length > 0 {
            let f = DecoratedFragment(textElement: textElement, range: textElement.elementRange)
            f.decoration = s.attribute(.mdDecoration, at: 0, effectiveRange: nil) as? Decoration
            f.ruleVisible = s.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor == .clear
            s.enumerateAttribute(.mdBullet, in: NSRange(location: 0, length: s.length)) { value, r, stop in
                guard let kind = value as? String else { return }
                f.bullet = (r.location, kind, s.attribute(.font, at: r.location, effectiveRange: nil) as? UIFont ?? styler.theme.font())
                stop.pointee = true
            }
            s.enumerateAttribute(.mdMath, in: NSRange(location: 0, length: s.length)) { value, r, _ in
                if let image = value as? UIImage { f.maths.append((r.location, image)) }
            }
            if f.decoration != nil || f.bullet != nil || !f.maths.isEmpty { return f }
        }
        return NSTextLayoutFragment(textElement: textElement, range: textElement.elementRange)
    }

    // MARK: - Text view delegate

    func textViewDidChange(_ textView: UITextView) {
        // `dirty == nil`: this change is styled already (the app calls this function by hand after its own edits).
        guard textView.markedTextRange == nil, let dirty else { return }
        #if DEBUG
        let t = CACurrentMediaTime()
        #endif
        restyle(edit: dirty)
        self.dirty = nil
        hideHeader(true) // typing: more room for the text
        #if DEBUG
        NSLog("MDPERF restyle after edit: %.1f ms for %d chars", (CACurrentMediaTime() - t) * 1000, doc.textLength)
        #endif
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in self?.save() }
    }

    private var headerChanging = false
    private func hideHeader(_ hidden: Bool) {
        // A Mac has the room: the header stays.
        guard !headerChanging, !(hidden && Platform.isMac), let nav = navigationController, nav.isNavigationBarHidden != hidden else { return }
        // The change moves the text, and that calls `scrollViewDidScroll` again. Without this flag the two call each other with no end.
        headerChanging = true
        defer { headerChanging = false }
        nav.setNavigationBarHidden(hidden, animated: true)
    }

    /// A finger scroll down hides the header. A finger scroll up shows it. So does the top of the note.
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === textView, !headerChanging else { return }
        if scrollView.contentOffset.y <= -scrollView.adjustedContentInset.top { return hideHeader(false) }
        guard scrollView.isTracking else { return }
        let v = scrollView.panGestureRecognizer.velocity(in: scrollView).y
        // A note that almost fits on the screen keeps its header. If not, hide and show follow each other and the header flickers.
        let long = scrollView.contentSize.height > scrollView.bounds.height + 120
        if abs(v) > 150 { hideHeader(v < 0 && long) }
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        // A selection of whole paragraphs (triple tap) does not take the markdown marks at its two ends, for example the ticks of `code`.
        // Not when the user made that selection larger by hand (`lastSelection`): then the marks are wanted.
        let sel = textView.selectedRange, ns = textView.textStorage.string as NSString
        if sel.length > 0, sel.length < ns.length, doc.textLength == ns.length {
            let ends = { (r: NSRange) -> Int in var e = NSMaxRange(r); while e > r.location, [10, 13].contains(ns.character(at: e - 1)) { e -= 1 }; return e }
            let lines = ns.lineRange(for: sel)
            let trimmed = EditorCommands.trim(sel, markers: doc.spans.filter { $0.math == nil }.flatMap(\.markers), in: ns)
            if sel.location == lines.location, ends(sel) == ends(lines), trimmed != sel, trimmed != lastSelection {
                lastSelection = trimmed
                textView.selectedRange = trimmed // this function runs again from here
                return
            }
        }
        lastSelection = sel
        updateReveal()
        if textView.inputView != nil { panel.table = inTable }
    }

    func textViewShouldBeginEditing(_ textView: UITextView) -> Bool {
        if TableEditor.closing { return false } // UIKit gives the keyboard to this view when a table cell lets go of it
        // In reading state, a tap on a link opens the link. It does not start editing.
        if let dest = link(at: self.textView.lastTouch) { open(dest); return false }
        return todo(at: self.textView.lastTouch) == nil // a tap on a todo box only ticks the box
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        showButtons()
        overlays.values.forEach { ($0 as? TableEditor)?.clearSelection() }
        updateReveal()
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        showButtons()
        textView.inputView = nil // next time: letters first
        updateReveal()
    }

    /// Enter continues a list, a quote or a table.
    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        if host.richTables, !protectTable(range, text) { return false }
        guard text == "\n", styler.theme.livePreview, let edit = EditorCommands.newline(in: textView.textStorage.string as NSString, at: range) else { return true }
        perform(edit)
        return false
    }

    /// The source of a table in the table editor is hidden. An edit of the note text must not break it.
    /// False = the edit is refused (the table is selected, or the text goes to a new line).
    private func protectTable(_ range: NSRange, _ text: String) -> Bool {
        let ns = textView.textStorage.string as NSString
        guard doc.textLength == ns.length else { return true }
        for b in doc.blocks {
            guard case .table = b.kind else { continue }
            let r = b.range, end = NSMaxRange(r)
            if range.location > end { continue }
            if NSMaxRange(range) < r.location - 1 { break }
            let covers = range.location <= r.location && NSMaxRange(range) >= end
            let inside = NSIntersectionRange(range, r).length > 0 || (range.location > r.location && range.location < end)
            // Delete of the line end after the table, with text on the next line: that text would join the last row.
            let joins = text.isEmpty && range.location == end && range.length > 0 && NSMaxRange(range) < ns.length
                && !["\n", "\r"].contains(ns.substring(with: NSRange(location: NSMaxRange(range), length: 1)))
            if (inside && !covers) || joins {
                textView.selectedRange = r // as in Apple Notes: the first delete selects the table, the second one removes it
                return false
            }
            // Typing at the start of the table goes to a new paragraph above it.
            if range.length == 0, range.location == r.location, !text.isEmpty {
                let start = ns.lineRange(for: NSRange(location: r.location, length: 0)).location
                let new = text == "\n" ? text : text + "\n\n"
                perform(Edit(range: NSRange(location: start, length: 0), text: new, selection: NSRange(location: start + (text as NSString).length, length: 0)))
                return false
            }
            // Typing at the end of the table goes to a new paragraph below it.
            if range.length == 0, range.location == end, !text.isEmpty, text != "\n" {
                perform(Edit(range: range, text: "\n\n" + text, selection: NSRange(location: end + 2 + (text as NSString).length, length: 0)))
                return false
            }
        }
        return true
    }

    // MARK: - Keyboard bar and commands

    private var inTable: Bool {
        EditorCommands.tableRange(in: textView.textStorage.string as NSString, at: textView.selectedRange.location) != nil
    }

    private func perform(_ edit: Edit?) {
        if let edit { write(edit.text, in: edit.range, selection: edit.selection) }
    }

    /// An edit of the app itself (a command, a table change). It goes to the text storage with its own undo step.
    /// Not through `textView.replace`: that is the keyboard code, and it sometimes changed "---" to a long dash and quotes
    /// to curly quotes, also outside the range. The undo step of iOS then had a wrong range, and Undo stopped the app on the Mac (2026-12-09).
    private func write(_ text: String, in range: NSRange, selection: NSRange) {
        let store = textView.textStorage
        guard NSMaxRange(range) <= store.length else { return }
        let old = (store.string as NSString).substring(with: range)
        store.replaceCharacters(in: range, with: text)
        let new = NSRange(location: range.location, length: (text as NSString).length)
        textView.undoManager?.registerUndo(withTarget: self) { $0.write(old, in: new, selection: NSRange(location: NSMaxRange(range), length: 0)) }
        textView.selectedRange = selection
        textViewDidChange(textView)
    }

    // MARK: - Add a picture

    private func pickPhoto() {
        var config = PHPickerConfiguration() // Apple's picker runs outside the app: no photo permission is necessary
        config.filter = .images
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let p = results.first?.itemProvider else { return }
        // A PNG (screenshot, drawing) stays as it is. All other types (HEIC, RAW, ...) become a JPEG that each markdown app can show.
        let png = p.hasItemConformingToTypeIdentifier(UTType.png.identifier)
        p.loadDataRepresentation(forTypeIdentifier: (png ? UTType.png : UTType.image).identifier) { [weak self] data, _ in
            guard let data else { return }
            self?.io.async { self?.addPicture(data, png: png) }
        }
    }

    private func pastePicture() {
        let board = UIPasteboard.general
        if let d = board.data(forPasteboardType: UTType.png.identifier) { io.async { self.addPicture(d, png: true) } }
        else if let image = board.image {
            // A photo becomes a JPEG. All other pictures (a screenshot on the Mac comes as TIFF) become a PNG: a JPEG makes text unsharp.
            let photo = board.contains(pasteboardTypes: [UTType.jpeg.identifier, UTType.heic.identifier])
            if photo, let d = image.jpegData(compressionQuality: 0.85) { io.async { self.addPicture(d, png: false) } }
            else if let d = image.pngData() { io.async { self.addPicture(d, png: true) } }
        }
    }

    /// Saves the picture in the picture folder of Settings and writes its link at the cursor. Runs on `io`.
    private func addPicture(_ data: Data, png: Bool) {
        var data = data
        if !png {
            // ponytail: longest side 2048 pixels, JPEG quality 0.85. Make it a setting if users want full size photos.
            guard let src = CGImageSourceCreateWithData(data as CFData, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                      kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 2048] as CFDictionary),
                  let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.85) else { return }
            data = jpeg
        }
        let folder = Settings.pictureFolder(note: file.url.deletingPathExtension().lastPathComponent)
        let base = file.url.deletingLastPathComponent()
        let dir = folder.isEmpty ? base : base.appendingPathComponent(folder, isDirectory: true)
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        let stem = "IMG-" + f.string(from: Date())
        var saved: String?
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            // Never write over a file that is there.
            for n in 1...99 where saved == nil {
                let name = stem + (n == 1 ? "" : "-\(n)") + (png ? ".png" : ".jpg")
                do { try data.write(to: dir.appendingPathComponent(name), options: .withoutOverwriting); saved = name }
                catch CocoaError.fileWriteFileExists { continue }
            }
        } catch { NSLog("MDFILE picture not saved: \(error)") }
        DispatchQueue.main.async {
            guard let saved else {
                // The file browser gives the app one file only. A new file next to the note needs the notes folder.
                let alert = UIAlertController(title: "Cannot Save the Picture",
                                              message: "The app cannot write in the folder of this note. Choose the notes folder in Settings, then try again.", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "Settings", style: .default) { _ in Settings.present(from: self) })
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                self.present(alert, animated: true)
                return
            }
            self.perform(EditorCommands.picture((folder.isEmpty ? "" : folder + "/") + saved, in: self.textView.textStorage.string as NSString, selection: self.textView.selectedRange))
        }
    }

    private func press(_ key: Key) {
        switch key {
        case .cmd(.photo): pickPhoto()
        case .cmd(.find): find(replace: false)
        case .cmd(.findReplace): find(replace: true)
        case .cmd(.sidebar): (splitViewController as? SidebarController)?.toggleList()
        case .cmd(.palette): showPalette()
        case .cmd(.recent): showRecent()
        case .cmd(let c) where Shortcut.toggles[c] != nil:
            Settings.toggle(Shortcut.toggles[c]!) // `settingsChanged` does the rest
            return
        case .cmd(let c):
            perform(EditorCommands.edit(c, in: textView.textStorage.string as NSString, selection: textView.selectedRange))
            // A new table: go straight into its first cell.
            if c == .table, host.richTables, let editor = tableEditor(at: textView.selectedRange.location) { editor.focus(1, 0) }
        case .undo: textView.undoManager?.undo()
        case .redo: textView.undoManager?.redo()
        case .space: textView.insertText(" ")
        case .backspace: textView.deleteBackward()
        case .enter:
            if textView(textView, shouldChangeTextIn: textView.selectedRange, replacementText: "\n") { textView.insertText("\n") }
        case .panel:
            textView.inputView = textView.inputView == nil ? panel : nil
            panel.table = inTable
            textView.reloadInputViews()
        case .dismiss: textView.resignFirstResponder()
        }
        textViewDidChange(textView)
    }

    /// Shortcuts for a physical keyboard. Only while the cursor is in the note text (a table cell of the table editor has its own, in `TableEditor`).
    override var keyCommands: [UIKeyCommand]? {
        // Find works with no cursor in the note too, and in read only (the system has Command-F only while the text view has the keyboard).
        let all = Shortcut.current
        let find = all.filter { Shortcut.app.contains($0.command) && $0.command != .sidebar }.map { $0.keyCommand(#selector(shortcut)) }
        guard textView.isFirstResponder, !Settings.readOnly else { return find }
        let table = inTable // raw table text (Table Editor off)
        // Tab and Shift-Tab in a list item move it in and out. In other text Tab stays a tab. Not in `Shortcut.all`: the two keys are fixed.
        let list = !table && EditorCommands.inList(textView.textStorage.string as NSString, textView.selectedRange)
        let tabs = !list ? [] : [Shortcut(input: "\t", flags: [], command: .indent), Shortcut(input: "\t", flags: .shift, command: .outdent)]
        // Shift-Command-V: paste with no formatting. The keys are fixed, as on a Mac.
        let plain = UIKeyCommand(input: "v", modifierFlags: [.command, .shift], action: #selector(pastePlain))
        return find + [plain] + (tabs + all.filter { !Shortcut.app.contains($0.command) && (!$0.table || table) }).map { $0.keyCommand(#selector(shortcut)) }
    }

    /// Apple's find bar on the note text. It searches the raw markdown. Replace goes through the text view, so `protectTable` and the styler see each change.
    private func find(replace: Bool) {
        guard loaded else { return }
        textView.becomeFirstResponder()
        textView.findInteraction?.presentFindNavigator(showingReplace: replace && !Settings.readOnly)
    }

    /// The command palette: all commands that work now, in a sheet with a search field.
    private func showPalette() {
        guard loaded, presentedViewController == nil else { return }
        let typing = textView.isFirstResponder && !Settings.readOnly
        let table = inTable
        var items = Shortcut.current.filter { s in
            if s.command == .palette || (s.command == .sidebar && !(splitViewController is SidebarController)) { return false }
            if s.command == .findReplace && Settings.readOnly { return false }
            return Shortcut.app.contains(s.command) || (typing && (!s.table || table))
        }
        if typing { items.append(Shortcut(input: "", flags: [], command: .photo)) }
        let sheet = UIHostingController(rootView: Palette(items: items) { [weak self] c in
            self?.dismiss(animated: true) {
                guard let self else { return }
                if typing { self.textView.becomeFirstResponder() }
                if let c { self.press(.cmd(c)) }
            }
        })
        if let s = sheet.sheetPresentationController { s.detents = [.medium(), .large()] }
        present(sheet, animated: true)
    }

    /// The notes that the app opened last (the list of the widget, 30 at most), without this note. A pick goes the way of a tap on the widget.
    private func showRecent() {
        guard loaded, presentedViewController == nil else { return }
        let here = url.standardizedFileURL.path
        let sheet = UIHostingController(rootView: RecentNotes(notes: Pinned.notes.filter { $0.path != here }) { [weak self] note in
            self?.dismiss(animated: true) {
                var link = URLComponents(string: "markdowner://note")!
                link.queryItems = [URLQueryItem(name: "path", value: note?.path)]
                if note != nil, let url = link.url { (self?.view.window?.windowScene?.delegate as? SceneDelegate)?.open(url) }
            }
        })
        if let s = sheet.sheetPresentationController { s.detents = [.medium(), .large()] }
        present(sheet, animated: true)
    }

    @objc private func shortcut(_ k: UIKeyCommand) {
        if let c = Shortcut.command(of: k) { press(.cmd(c)) }
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    /// Mac: a hand pointer above a link and a checkbox (the owner, 2026-12-09).
    /// ponytail: an iPad app on a Mac has no API for the pointer, so this goes to AppKit through the runtime (as `Look.paintMacWindows`). Remove it if Apple's review refuses it.
    private var hand = false
    @objc private func hovered(_ g: UIHoverGestureRecognizer) {
        HoverScroll.pointer(g) // the scroll bar of a wide block goes away when the pointer is not above the block
        let p = g.location(in: textView)
        let on = g.state != .ended && g.state != .cancelled && (link(at: p) != nil || todo(at: p) != nil)
        guard on || hand else { return }
        hand = on
        // Set at each move while above the item: the text view sets its own pointer again and again.
        let cursor = (NSClassFromString("NSCursor") as? NSObject.Type)?.value(forKey: on ? "pointingHandCursor" : "IBeamCursor") as? NSObject
        _ = cursor?.perform(NSSelectorFromString("set"))
    }

    /// Formatted text from the clipboard becomes markdown. In a code block, and when the text has no formatting, the plain text goes in.
    private func pasteHTML(_ html: String) {
        let at = textView.selectedRange
        let inCode = doc.blocks.contains { if case .code = $0.kind { return NSLocationInRange(at.location, $0.range) } else { return false } }
        if inCode { return textView.pastePlain() }
        Paste.markdown(html: html) { [weak self] markdown in
            guard let self, self.textView.selectedRange == at, let markdown else { self?.textView.pastePlain(); return }
            self.perform(Edit(range: at, text: markdown, selection: NSRange(location: at.location + (markdown as NSString).length, length: 0)))
        }
    }
    @objc private func pastePlain() { textView.pastePlain() }

    @objc private func tappedText(_ g: UITapGestureRecognizer) {
        // Command-click follows a link, also while the note has the cursor (a click alone puts the cursor there).
        if g.modifierFlags.contains(.command), let dest = link(at: g.location(in: textView)) { return open(dest) }
        if Settings.readOnly {
            // Read only: no "begin editing" call comes, so the link opens from here.
            if let dest = link(at: g.location(in: textView)) { open(dest) }
            return
        }
        guard let box = todo(at: g.location(in: textView)) else { return }
        perform(EditorCommands.toggleTodo(in: textView.textStorage.string as NSString, box: box, linked: Settings.linkedTodos, sink: Settings.sinkTodos, selection: textView.selectedRange))
    }

    /// The range of "[ ]" or "[x]" when the point is on a todo box.
    private func todo(at point: CGPoint) -> NSRange? {
        guard let pos = textView.closestPosition(to: point) else { return nil }
        let caret = textView.caretRect(for: pos)
        guard abs(caret.midY - point.y) < max(caret.height, 24), abs(caret.minX - point.x) < 30 else { return nil }
        let i = textView.offset(from: textView.beginningOfDocument, to: pos), storage = textView.textStorage
        for j in (i - 3)...(i + 1) where j >= 0 && j < storage.length {
            var r = NSRange()
            let window = NSRange(location: max(0, j - 3), length: min(storage.length, j + 4) - max(0, j - 3))
            if let kind = storage.attribute(.mdBullet, at: j, longestEffectiveRange: &r, in: window) as? String, kind != "dot", r.length == 3 { return r }
        }
        return nil
    }

    // MARK: - Links and contents

    private func link(at point: CGPoint) -> String? { linkRange(at: point)?.dest }

    private func linkRange(at point: CGPoint) -> (dest: String, range: NSRange)? {
        guard let pos = textView.closestPosition(to: point) else { return nil }
        let caret = textView.caretRect(for: pos)
        guard abs(caret.midY - point.y) < caret.height, abs(caret.minX - point.x) < 24 else { return nil }
        let i = textView.offset(from: textView.beginningOfDocument, to: pos)
        let storage = textView.textStorage
        for j in [i, i - 1] where j >= 0 && j < storage.length {
            var r = NSRange()
            if let dest = storage.attribute(.mdLink, at: j, longestEffectiveRange: &r, in: NSRange(location: 0, length: storage.length)) as? String, !dest.isEmpty { return (dest, r) }
        }
        return nil
    }

    /// Long press on a link while no keyboard is up. With the keyboard up, a long press moves the cursor.
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard !textView.isFirstResponder, let l = linkRange(at: location) else { return nil }
        menuLink = l.range
        var items = [menuAction("Open", "arrow.up.forward.square") { [weak self] in self?.open(l.dest) },
                     menuAction("Copy Link", "doc.on.doc") { UIPasteboard.general.string = l.dest },
                     menuAction("Share", "square.and.arrow.up") { [weak self] in
                         let url = URL(string: l.dest).flatMap { $0.scheme == nil ? nil : $0 }
                         self?.share([url ?? l.dest as Any])
                     }]
        if !Settings.readOnly {
            items.append(menuAction("Edit Link", "pencil") { [weak self] in
                guard let self, NSMaxRange(l.range) <= self.textView.textStorage.length else { return }
                self.textView.lastTouch = CGPoint(x: -1000, y: -1000) // not on the link: a touch on a link opens it and stops the edit
                self.textView.becomeFirstResponder()
                self.textView.selectedRange = NSRange(location: l.range.location + 1, length: 0) // the cursor in the link shows its markdown
            })
        }
        return UIContextMenuConfiguration(actionProvider: { _ in UIMenu(title: l.dest, children: items) })
    }

    /// Only the link text lifts, not the whole note.
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configuration: UIContextMenuConfiguration, highlightPreviewForItemWithIdentifier identifier: NSCopying) -> UITargetedPreview? {
        guard let a = textView.position(from: textView.beginningOfDocument, offset: menuLink.location),
              let b = textView.position(from: a, offset: menuLink.length), let range = textView.textRange(from: a, to: b) else { return nil }
        // ponytail: a link on two lines lifts the full width of the two lines.
        let rects = textView.selectionRects(for: range).map(\.rect).filter { $0.width > 1 }
        guard let first = rects.first else { return nil }
        return menuPreview(of: textView, rect: rects.reduce(first) { $0.union($1) }.insetBy(dx: -4, dy: -2))
    }

    private func open(_ dest: String) {
        if dest.hasPrefix("#") {
            let slug = { (s: String) in
                s.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" || $0 == "_" }.replacingOccurrences(of: " ", with: "-")
            }
            // A moment later: the tap that opened the link is still in progress, and the text view moves back when it ends.
            if let h = doc.headings.first(where: { slug($0.title) == dest.dropFirst().lowercased() }) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { self.scroll(to: h.location) }
            }
        } else if let url = URL(string: dest), ["http", "https", "mailto"].contains(url.scheme ?? "") {
            UIApplication.shared.open(url)
        } else if let path = dest.split(separator: "#").first?.removingPercentEncoding, URL(string: dest)?.scheme == nil {
            // A link to another note next to this one.
            let url = URL(fileURLWithPath: path, relativeTo: file.url.deletingLastPathComponent()).standardizedFileURL
            // Not while this screen still moves in or out, and not under an alert.
            guard ["md", "markdown", "txt"].contains(url.pathExtension.lowercased()), presentedViewController == nil,
                  navigationController?.topViewController === self, navigationController?.transitionCoordinator == nil else { return }
            save()
            io.async {
                let ok = FileManager.default.isReadableFile(atPath: url.path)
                DispatchQueue.main.async {
                    guard self.presentedViewController == nil, self.navigationController?.topViewController === self else { return }
                    guard ok else {
                        let alert = UIAlertController(title: "Cannot Open Note", message: "“\(url.lastPathComponent)” is not there, or the app has no access. Choose the notes folder in Settings.", preferredStyle: .alert)
                        alert.addAction(UIAlertAction(title: "OK", style: .cancel))
                        return self.present(alert, animated: true)
                    }
                    self.hideHeader(false)
                    self.navigationController?.pushViewController(EditorViewController(url: url), animated: true)
                }
            }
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
        // TextKit 2 guesses the height of text that is not on screen. The guess is wrong for a long note or large text.
        // So: jump, let the text view do the layout there, then measure again. Stop when the place does not move.
        // ponytail: no animation, a jump that corrects itself in an animation needs the scroll delegate; add when the hard jump annoys.
        for _ in 0..<4 {
            tlm.ensureLayout(for: upTo)
            tlm.ensureLayout(for: NSTextRange(location: loc))
            guard let fragment = tlm.textLayoutFragment(for: loc) else { return }
            let top = textView.adjustedContentInset.top
            let maxY = max(-top, textView.contentSize.height - textView.bounds.height + textView.adjustedContentInset.bottom)
            let y = min(fragment.layoutFragmentFrame.minY + textView.textContainerInset.top - 8 - top, maxY)
            if abs(textView.contentOffset.y - y) < 1 { break }
            textView.setContentOffset(CGPoint(x: 0, y: y), animated: false)
            textView.layoutIfNeeded()
        }
        placeOverlays()
    }

    // MARK: - Save and conflicts

    @objc private func saveNow() { save() }

    /// Leaves the editor, with any alert on top of it.
    private func leave() {
        // The Sidebar switch changed: the note is saved, `SceneDelegate` makes the new main screen and opens the note again.
        if let onLeave { self.onLeave = nil; return onLeave() }
        // Sidebar: the user chose another note in the list. This note is saved, so the next one can come.
        if (splitViewController as? SidebarController)?.proceed() == true { return }
        // A note opened from a link goes back to the note with the link.
        if let nav = navigationController, nav.viewControllers.count > 1 {
            nav.setNavigationBarHidden(false, animated: false)
            nav.popViewController(animated: true)
            if let below = nav.viewControllers.last as? EditorViewController { UserDefaults.standard.set(below.url.standardizedFileURL.path, forKey: "lastNote") }
            return
        }
        UserDefaults.standard.removeObject(forKey: "lastNote") // back to the file list: the next start shows the list
        view.window?.layer.add(Slide.from(.fromLeft), forKey: nil)
        navigationController?.presentingViewController?.dismiss(animated: false)
    }

    /// Back button. Saves first. Never traps the user when the drive is slow or the save fails.
    func close() {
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

    var url: URL { file.url }
    /// Runs one time in place of the normal way out of the note, after the save of `close`.
    var onLeave: (() -> Void)?

    /// The home screen widget shows this note, or stops to show it.
    private func pin(_ on: Bool) {
        guard on else { return Pinned.unpin() }
        Pinned.store.set(Settings.linkedTodos, forKey: "linked")
        Pinned.store.set(Settings.sinkTodos, forKey: "sink")
        Pinned.pin(url)
        let alert = UIAlertController(title: "Shown in the Widget", message: "The Markdowner widgets now show this note. To add a widget, touch and hold the Home Screen, then tap Edit and Add Widget. To show a different note in one widget, touch and hold that widget and tap Edit Widget.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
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
                case .success(.saved):
                    Pinned.update(self.url, text: text)
                    then?(true)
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
