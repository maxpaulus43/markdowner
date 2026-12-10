import UIKit
import WebKit
import ImageIO

/// Makes the overlay views for tables, images and Mermaid diagrams, and knows their heights.
/// To add a block type: add a case to `BlockKind`, then handle it in `height` and `view`.
final class BlockHost {
    var baseURL: URL?
    var onResize: ((String) -> Void)?
    /// The picture of an inline formula is ready. Gets the LaTeX source.
    var onMath: ((String) -> Void)?
    var onTap: ((UIView) -> Void)?
    /// "View" in the long press menu of a picture or diagram. Gets a file to show in Apple's viewer.
    var onPreview: ((URL) -> Void)?
    /// "Share" and "Delete" in the long press menus. Delete gets the block view.
    var onShare: (([Any]) -> Void)?
    var onDelete: ((UIView) -> Void)?
    /// Table editor events: the table text changed / its height or active cell changed.
    var onTableChange: ((TableEditor) -> Void)?
    var onTableLayout: ((TableEditor) -> Void)?
    var richTables: Bool { styler.theme.richTables }

    private let styler: MarkdownStyler
    private var tables: [String: TableView.Layout] = [:]
    private var sizes: [String: CGSize] = [:]
    private var codes: [String: NSAttributedString] = [:]
    private var files: [String: URL] = [:]
    private var failed = Set<String>()
    private var loading = Set<String>()
    private let images = NSCache<NSString, UIImage>()
    /// `NSCache` can drop a picture at once (seen on the Mac, 2026-12-08). Then the view asked for a new load, the load put the picture
    /// in the cache, the cache dropped it again: "Loading image…" for ever. So a new picture also stays here until a view takes it.
    private var fresh: [String: UIImage] = [:]
    private func keep(_ image: UIImage, _ key: String) { images.setObject(image, forKey: key as NSString); fresh[key] = image }
    private func cached(_ key: String) -> UIImage? { fresh.removeValue(forKey: key) ?? images.object(forKey: key as NSString) }

    init(styler: MarkdownStyler) {
        self.styler = styler
        styler.mathImage = { [weak self] in self?.math($0, display: false) }
    }

    /// The picture of a formula, or nil while MathJax draws it (then `onResize` or `onMath` runs). Black; draw it with the text color.
    func math(_ tex: String, display: Bool) -> UIImage? {
        let key = (display ? "math:" : "$:") + tex
        if let image = cached(key) { return image }
        guard !failed.contains(key), loading.insert(key).inserted else { return nil }
        Mermaid.shared.renderMath(tex, display: display, size: styler.theme.size) { [weak self] image in
            guard let self else { return }
            self.loading.remove(key)
            if let image { self.keep(image, key); self.sizes[key] = image.size } else { self.failed.insert(key) }
            if display { self.onResize?(key) } else { self.tables.removeAll(); self.onMath?(tex) }
        }
        return nil
    }

    func height(for block: Block, width: CGFloat) -> CGFloat {
        switch block.kind {
        case .table(let data):
            guard richTables else { return tableLayout(block.key, data).size.height + 12 }
            // The table that is edited now knows its own height (the active cell shows raw markdown).
            if let e = TableEditor.active, e.model.trimmed == data.trimmed { return e.height }
            return tableLayout(block.key, data).size.height + TableEditor.top + 12
        case .image:
            guard let s = sizes[block.key], s.width > 0 else { return failed.contains(block.key) ? 44 : 120 }
            return s.height * min(1, width / s.width) + 12
        case .mermaid:
            guard let s = sizes[block.key] else { return failed.contains(block.key) ? 44 : 120 }
            return s.height + 12
        case .math:
            guard let s = sizes[block.key] else { return 44 }
            return s.height + 12
        case .code(let text, let language):
            let lines = codeText(block.key, text, language).string.utf16.reduce(1) { $1 == 10 ? $0 + 1 : $0 }
            return CGFloat(lines) * codeLineHeight + 32
        }
    }

    private var codeLineHeight: CGFloat { ceil(styler.theme.font(mono: true).lineHeight) }

    private func codeText(_ key: String, _ text: String, _ language: String?) -> NSAttributedString {
        if let s = codes[key] { return s }
        let code = text.hasSuffix("\n") ? String(text.dropLast()) : text
        let s = NSMutableAttributedString(string: code, attributes: [.font: styler.theme.font(mono: true), .foregroundColor: styler.theme.codeText])
        for t in Highlighter.tokens(code, language: language) { s.addAttribute(.foregroundColor, value: t.color, range: t.range) }
        codes[key] = s
        return s
    }

    func view(for block: Block, width: CGFloat, traits: UITraitCollection) -> UIView {
        let h = height(for: block, width: width)
        if richTables, case .table(let data) = block.kind {
            let editor = TableEditor(model: data, styler: styler, frame: CGRect(x: 0, y: 0, width: width, height: h))
            editor.onChange = { [weak self] in self?.onTableChange?($0) }
            editor.onLayout = { [weak self] in self?.onTableLayout?($0) }
            editor.onDelete = { [weak self] in self?.onDelete?($0) }
            return editor
        }
        let container = TapView(frame: CGRect(x: 0, y: 0, width: width, height: h))
        container.action = { [weak self, weak container] in if let container { self?.onTap?(container) } }
        let content = CGRect(x: 0, y: 6, width: width, height: h - 12)
        let dark = traits.userInterfaceStyle == .dark
        // The last item of each long press menu. Not in read only.
        let delete = { [weak self, weak container] (title: String) -> [UIMenuElement] in
            Settings.readOnly ? [] : [menuAction(title, "trash", delete: true) { if let container { self?.onDelete?(container) } }]
        }

        switch block.kind {
        case .table(let data):
            let table = TableView(layout: tableLayout(block.key, data))
            container.addSubview(scroller(table, frame: content))
            container.accessibilityLabel = "Table. " + data.rows[0].joined(separator: ", ")
            container.menu = { [menuAction("Copy Table", "doc.on.doc") { UIPasteboard.general.string = data.markdown().text }] + delete("Delete Table") }

        case .image(let source, let alt):
            if let s = sizes[block.key], let image = cached(block.key) {
                let iv = UIImageView(image: image)
                let w = min(s.width, width)
                iv.frame = CGRect(x: 0, y: 6, width: w, height: s.height * w / s.width)
                iv.contentMode = .scaleAspectFit
                container.addSubview(iv)
            } else if failed.contains(block.key) {
                container.addSubview(placeholder("Image not available: " + (alt.isEmpty ? source : alt), frame: content))
            } else {
                container.addSubview(placeholder("Loading image…", frame: content))
                loadImage(key: block.key, source: source, maxPixel: max(width, 320) * traits.displayScale, scale: traits.displayScale)
            }
            container.accessibilityLabel = "Image. " + alt
            pictureMenu(container, source: false, file: { [weak self] in self?.files[block.key] }) { [weak self] in
                // The whole picture when iOS can read the file. If not (SVG), the small one on screen.
                (self?.files[block.key]).flatMap { UIImage(contentsOfFile: $0.path) } ?? self?.images.object(forKey: block.key as NSString)
            }

        case .mermaid(let source):
            let cacheKey = block.key + (dark ? "#dark" : "#light")
            if let image = cached(cacheKey) {
                container.addSubview(scroller(UIImageView(image: image), frame: content))
            } else if failed.contains(block.key) {
                container.addSubview(placeholder("Diagram has an error. Tap to edit.", frame: content))
            } else {
                container.addSubview(placeholder("Drawing diagram…", frame: content))
                guard loading.insert(cacheKey).inserted else { break }
                Mermaid.shared.render(source, dark: dark) { [weak self] image in
                    guard let self else { return }
                    self.loading.remove(cacheKey)
                    if let image { self.keep(image, cacheKey); self.sizes[block.key] = image.size }
                    else { self.failed.insert(block.key) }
                    self.onResize?(block.key)
                }
            }
            container.accessibilityLabel = "Diagram"
            let image = { [weak self] in self?.images.object(forKey: cacheKey as NSString) }
            pictureMenu(container, source: true, file: {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("Diagram.png")
                return (try? image()?.pngData()?.write(to: url)) != nil ? url : nil
            }, image: image)

        case .math(let tex):
            if let image = math(tex, display: true) {
                let iv = UIImageView(image: image.withRenderingMode(.alwaysTemplate))
                iv.tintColor = styler.theme.text
                let scroll = scroller(iv, frame: content)
                iv.frame.origin.x = max(0, (width - image.size.width) / 2) // in the middle, as on GitHub
                container.addSubview(scroll)
            } else {
                container.addSubview(placeholder(failed.contains(block.key) ? "Formula has an error. Tap to edit." : "Drawing formula…", frame: content))
            }
            container.accessibilityLabel = "Formula. " + tex
            container.menu = { [menuAction("Copy LaTeX", "doc.on.doc") { UIPasteboard.general.string = tex }] + delete("Delete Formula") }

        case .code(let text, let language):
            let s = codeText(block.key, text, language)
            let w = ceil(s.boundingRect(with: CGSize(width: 100_000, height: 100_000), options: .usesLineFragmentOrigin, context: nil).width)
            let label = CodeView(s, lineHeight: codeLineHeight, width: w, traits: traits)
            let box = UIView(frame: content)
            box.backgroundColor = styler.theme.codeBackground
            box.layer.cornerRadius = 8
            let sv = scroller(label, frame: box.bounds.insetBy(dx: 0, dy: 10))
            sv.contentInset = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
            sv.contentOffset.x = -12
            box.addSubview(sv)
            container.addSubview(box)
            // Copy button: the code only, without the fence lines.
            let icon = { UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(scale: .small)) }
            var cfg = UIButton.Configuration.plain()
            cfg.image = icon("doc.on.doc")
            cfg.baseForegroundColor = .secondaryLabel
            cfg.background.backgroundColor = styler.theme.codeBackground
            let copy = UIButton(configuration: cfg)
            copy.frame = CGRect(x: box.bounds.width - 38, y: 0, width: 38, height: min(38, box.bounds.height))
            let doCopy = { [weak copy] in
                UIPasteboard.general.string = s.string
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                copy?.configuration?.image = icon("checkmark")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copy?.configuration?.image = icon("doc.on.doc") }
            }
            copy.addAction(UIAction { _ in doCopy() }, for: .touchUpInside)
            box.addSubview(copy)
            container.accessibilityLabel = "Code. " + s.string
            container.accessibilityCustomActions = [UIAccessibilityCustomAction(name: "Copy code") { _ in doCopy(); return true }]
            container.menu = {
                [menuAction("Copy Code", "doc.on.doc") { doCopy() },
                 menuAction("Copy as Markdown", "chevron.left.forwardslash.chevron.right") { UIPasteboard.general.string = "```\(language ?? "")\n\(s.string)\n```" }]
                + delete("Delete Code Block")
            }
        }
        container.isAccessibilityElement = true
        return container
    }

    /// Long press menu of a picture or a diagram. `file` gives the file for the viewer and for Share. `source` adds "Edit Source".
    private func pictureMenu(_ container: TapView, source: Bool, file: @escaping () -> URL?, image: @escaping () -> UIImage?) {
        container.menu = { [weak self, weak container] in
            var items: [UIMenuElement] = []
            if let url = file() {
                items = [menuAction("View", "eye") { self?.onPreview?(url) },
                         menuAction("Copy Picture", "doc.on.doc") { UIPasteboard.general.image = image() },
                         menuAction("Share", "square.and.arrow.up") { self?.onShare?([url]) }]
            }
            guard !Settings.readOnly else { return items }
            if source { items.append(menuAction("Edit Source", "pencil") { container?.action?() }) }
            return items + [menuAction("Delete", "trash", delete: true) { if let container { self?.onDelete?(container) } }]
        }
    }

    private func tableLayout(_ key: String, _ data: TableModel) -> TableView.Layout {
        if let l = tables[key] { return l }
        if tables.count > 200 { tables = [:] } // each key press in a table makes a new entry
        let l = TableView.Layout(data, styler: styler)
        tables[key] = l
        return l
    }

    private func scroller(_ content: UIView, frame: CGRect) -> UIScrollView {
        let sv = HoverScroll(frame: frame)
        sv.contentSize = content.bounds.size
        sv.contentInsetAdjustmentBehavior = .never // no safe-area shift of the content
        sv.addSubview(content)
        return sv
    }

    private func placeholder(_ text: String, frame: CGRect) -> UILabel {
        let label = UILabel(frame: frame)
        label.text = text
        label.font = .preferredFont(forTextStyle: .footnote)
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        label.backgroundColor = styler.theme.codeBackground
        label.layer.cornerRadius = 8
        label.layer.masksToBounds = true
        return label
    }

    private func loadImage(key: String, source: String, maxPixel: CGFloat, scale: CGFloat) {
        guard loading.insert(key).inserted else { return }
        let remote = URL(string: source).flatMap { ["http", "https"].contains($0.scheme ?? "") ? $0 : nil }
        let url = remote ?? URL(fileURLWithPath: source.removingPercentEncoding ?? source, relativeTo: baseURL)
        DispatchQueue.global(qos: .userInitiated).async {
            // Downsample at decode time. The full image never sits in memory.
            var image: UIImage?
            var natural = CGSize.zero
            // ponytail: remote images load with a blocking read on a background queue. Use URLSession with a disk cache if this is slow.
            var file = url
            var data: Data?
            if remote != nil {
                data = try? Data(contentsOf: url)
                // Keep a copy on disk for Apple's viewer.
                file = FileManager.default.temporaryDirectory.appendingPathComponent(url.lastPathComponent.isEmpty ? "image" : url.lastPathComponent)
                try? data?.write(to: file)
            }
            let src = remote != nil ? data.flatMap { CGImageSourceCreateWithData($0 as CFData, nil) } : CGImageSourceCreateWithURL(url as CFURL, nil)
            if let src, let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
               let w = props[kCGImagePropertyPixelWidth] as? CGFloat, let h = props[kCGImagePropertyPixelHeight] as? CGFloat,
               let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                   kCGImageSourceCreateThumbnailFromImageAlways: true,
                   kCGImageSourceCreateThumbnailWithTransform: true,
                   kCGImageSourceShouldCacheImmediately: true,
                   kCGImageSourceThumbnailMaxPixelSize: maxPixel] as CFDictionary) {
                image = UIImage(cgImage: cg, scale: scale, orientation: .up)
                let rotated = (cg.width > cg.height) != (w > h)
                natural = rotated ? CGSize(width: h, height: w) : CGSize(width: w, height: h)
                // A screenshot of a Retina screen has 2 or 3 pixels for each point (144 or 216 DPI). At one pixel for each point it is too large and not sharp.
                // ponytail: only these two values. A scan with 300 DPI stays as it is.
                if let dpi = props[kCGImagePropertyDPIWidth] as? CGFloat, [144, 216].contains(dpi.rounded()) {
                    natural = CGSize(width: natural.width * 72 / dpi, height: natural.height * 72 / dpi)
                }
                // Mac: macOS shows an iPad app at 77 % (no setting turns that off for a window that can change its size).
                // So one pixel of the picture gets 1 / 0.77 points: then it is one pixel of the screen, and the picture is sharp while it fits in the text column.
                if Platform.isMac { natural = CGSize(width: natural.width / 0.77, height: natural.height / 0.77) }
            }
            // ImageIO cannot read SVG. The hidden web view can.
            var svg: Data?
            if image == nil, let d = data ?? (try? Data(contentsOf: url)), String(decoding: d.prefix(4096), as: UTF8.self).contains("<svg") { svg = d }
            DispatchQueue.main.async {
                let done = { (image: UIImage?, size: CGSize) in
                    self.loading.remove(key)
                    if let image { self.keep(image, key); self.sizes[key] = size; self.files[key] = file }
                    else { self.failed.insert(key) }
                    self.onResize?(key)
                }
                if let svg { Mermaid.shared.renderSVG(svg) { done($0, $0?.size ?? .zero) } } else { done(image, natural) }
            }
        }
    }
}

/// Mac: the scroll bar of a wide block shows only while the pointer is above the block (the owner, 2026-12-10).
/// Apple's bar stayed on screen after the pointer left (two tries), so on the Mac this view draws its own bar. The bar takes no drag.
/// On the iPhone and the iPad Apple's bar shows only during a scroll, as always.
final class HoverScroll: UIScrollView {
    private let bar = UIView()
    /// The view that shows its bar now.
    private static weak var shown: HoverScroll?

    override init(frame: CGRect) {
        super.init(frame: frame)
        guard Platform.isMac else { return }
        showsHorizontalScrollIndicator = false
        bar.backgroundColor = .label.withAlphaComponent(0.35)
        bar.layer.cornerRadius = 2
        bar.isHidden = true
        addSubview(bar)
        addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hover)))
    }
    required init?(coder: NSCoder) { fatalError() }

    /// A scroll view gets a layout pass at each scroll step, so the bar follows.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bar.isHidden, contentSize.width > bounds.width else { return bar.isHidden = true }
        let k = bounds.width / contentSize.width
        bar.frame = CGRect(x: contentOffset.x * (1 + k), y: bounds.maxY - 6, width: bounds.width * k, height: 4)
        bringSubviewToFront(bar)
    }

    @objc private func hover(_ g: UIHoverGestureRecognizer) { HoverScroll.pointer(g, in: self) }

    /// The pointer moved. The editor calls this too, for each move above the note:
    /// then the bar goes away also when this view gets no "pointer left" event.
    static func pointer(_ g: UIHoverGestureRecognizer, in view: HoverScroll? = nil) {
        let live = g.state == .began || g.state == .changed
        if let old = shown, !live || !old.bounds.contains(g.location(in: old)) { old.bar.isHidden = true; shown = nil }
        guard live, let view, view.bounds.contains(g.location(in: view)) else { return }
        shown = view
        view.bar.isHidden = false
        view.setNeedsLayout()
    }
}

/// Draws code line by line, in tiles. One label fails for a large block: a layer larger than about 5000 points stays empty.
private final class CodeView: UIView {
    override class var layerClass: AnyClass { CATiledLayer.self }
    private let lines: [NSAttributedString], lineHeight: CGFloat, traits: UITraitCollection

    init(_ s: NSAttributedString, lineHeight: CGFloat, width: CGFloat, traits: UITraitCollection) {
        var at = 0
        lines = s.string.components(separatedBy: "\n").map { line in
            let n = (line as NSString).length
            defer { at += n + 1 }
            return s.attributedSubstring(from: NSRange(location: at, length: n))
        }
        self.lineHeight = lineHeight
        self.traits = traits
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: CGFloat(lines.count) * lineHeight))
        isOpaque = false
        (layer as? CATiledLayer)?.tileSize = CGSize(width: 512, height: 512)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Runs on background threads (tiles). The colors need the right light or dark state there.
    override func draw(_ rect: CGRect) {
        let lo = max(0, Int(rect.minY / lineHeight)), hi = min(lines.count, Int(ceil(rect.maxY / lineHeight)))
        guard lo < hi else { return }
        traits.performAsCurrent { for i in lo..<hi { lines[i].draw(at: CGPoint(x: 0, y: CGFloat(i) * lineHeight)) } }
    }
}

/// One item of a long press menu.
func menuAction(_ title: String, _ symbol: String, delete: Bool = false, _ run: @escaping () -> Void) -> UIAction {
    UIAction(title: title, image: UIImage(systemName: symbol), attributes: delete ? .destructive : []) { _ in run() }
}

/// The part `rect` of `view` as the thing that a long press menu lifts. The view itself stays as it is.
func menuPreview(of view: UIView, rect: CGRect) -> UITargetedPreview? {
    guard let picture = view.resizableSnapshotView(from: rect, afterScreenUpdates: false, withCapInsets: .zero) else { return nil }
    let p = UIPreviewParameters()
    p.backgroundColor = Look.color(.background)
    return UITargetedPreview(view: picture, parameters: p, target: UIPreviewTarget(container: view, center: CGPoint(x: rect.midX, y: rect.midY)))
}

/// A block view. A tap shows its markdown. A long press opens `menu` (Apple's context menu).
private final class TapView: UIView, UIContextMenuInteractionDelegate {
    var action: (() -> Void)?
    var menu: (() -> [UIMenuElement])?
    override init(frame: CGRect) {
        super.init(frame: frame)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap)))
        addInteraction(UIContextMenuInteraction(delegate: self))
    }
    func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
        guard let items = menu?(), !items.isEmpty else { return nil }
        return UIContextMenuConfiguration(actionProvider: { _ in UIMenu(children: items) })
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func tap() { action?() }
}

/// Draws a whole table in one view. No subviews per cell.
/// ponytail: one bitmap per table. A giant table uses much memory. Use CATiledLayer if that happens.
final class TableView: UIView {
    struct Layout {
        var cells: [[NSAttributedString]] = []
        var colW: [CGFloat] = []
        var rowH: [CGFloat] = []
        var size = CGSize.zero
        static let pad = CGSize(width: 10, height: 7)
        static let br = try! NSRegularExpression(pattern: "<br\\s*/?>", options: .caseInsensitive)

        /// `raw`: the cell that is edited now. It is measured as plain text, with its markdown marks.
        init(_ data: TableModel, styler: MarkdownStyler, raw: (row: Int, col: Int)? = nil) {
            let rows = data.rows
            let cols = data.cols
            colW = Array(repeating: 56, count: cols) // an empty column must stay big enough to tap
            let box = CGSize(width: 260, height: CGFloat.greatestFiniteMagnitude)
            for (r, row) in rows.enumerated() {
                var out: [NSAttributedString] = []
                for c in 0..<cols {
                    let text = c < row.count ? row[c] : ""
                    let isRaw = raw.map { $0.row == r && $0.col == c } ?? false
                    let s = NSMutableAttributedString(attributedString: isRaw ? NSAttributedString(string: text + " ", attributes: styler.theme.base) : styler.render(text))
                    // "<br>" is a line break in a cell (GitHub does the same). The cell that is edited shows it as text.
                    if !isRaw {
                        for m in Layout.br.matches(in: s.string, range: NSRange(location: 0, length: s.length)).reversed() {
                            s.replaceCharacters(in: m.range, with: "\n")
                        }
                    }
                    let all = NSRange(location: 0, length: s.length)
                    let ps = NSMutableParagraphStyle()
                    ps.alignment = data.align[c] == "lr" ? .center : data.align[c] == "r" ? .right : .left
                    s.addAttribute(.paragraphStyle, value: ps, range: all)
                    if r == 0 { s.addAttribute(.font, value: styler.theme.font(bold: true), range: all) }
                    colW[c] = max(colW[c], ceil(s.boundingRect(with: box, options: .usesLineFragmentOrigin, context: nil).width) + Layout.pad.width * 2)
                    out.append(s)
                }
                cells.append(out)
            }
            for row in cells {
                let h = row.enumerated().map { c, s in
                    ceil(s.boundingRect(with: CGSize(width: colW[c] - Layout.pad.width * 2, height: box.height), options: .usesLineFragmentOrigin, context: nil).height)
                }.max() ?? 0
                rowH.append(max(h, ceil(styler.theme.font().lineHeight)) + Layout.pad.height * 2)
            }
            size = CGSize(width: colW.reduce(0, +) + 1, height: rowH.reduce(0, +) + 1)
        }
    }

    var table: Layout { didSet { frame.size = table.size; setNeedsDisplay() } }

    init(layout: Layout) {
        table = layout
        super.init(frame: CGRect(origin: .zero, size: layout.size))
        isOpaque = false
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        var y: CGFloat = 0.5
        for (r, row) in table.cells.enumerated() {
            var x: CGFloat = 0.5
            for (c, s) in row.enumerated() {
                let cell = CGRect(x: x, y: y, width: table.colW[c], height: table.rowH[r])
                if r == 0 || r % 2 == 0 {
                    (r == 0 ? Look.color(.code) : Look.color(.code).withAlphaComponent(0.4)).setFill()
                    UIRectFill(cell)
                }
                UIColor.separator.setStroke()
                UIBezierPath(rect: cell).stroke()
                s.draw(with: cell.insetBy(dx: Layout.pad.width, dy: Layout.pad.height), options: .usesLineFragmentOrigin, context: nil)
                x += table.colW[c]
            }
            y += table.rowH[r]
        }
    }
}

/// Renders Mermaid source to an image with one hidden web view. Works offline (bundled mermaid.min.js).
final class Mermaid: NSObject, WKNavigationDelegate {
    static let shared = Mermaid()

    private let web: WKWebView
    private var ready = false
    private var busy = false
    private var queue: [(js: String, args: [String: Any], done: (UIImage?) -> Void, raw: ((Any?) -> Void)?)] = []

    private override init() {
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        super.init()
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.isUserInteractionEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never // no safe-area shift in the snapshot
        web.navigationDelegate = self
        let html = """
        <html><head><meta name="viewport" content="width=device-width, initial-scale=1">
        <style>body{margin:0;background:transparent}#out{display:inline-block;padding:4px}</style>
        <script src="mermaid.min.js"></script></head><body><div id="out"></div></body></html>
        """
        web.loadHTMLString(html, baseURL: Bundle.main.bundleURL)
    }

    func render(_ source: String, dark: Bool, done: @escaping (UIImage?) -> Void) {
        let js = """
        mermaid.initialize({startOnLoad: false, securityLevel: 'strict', theme: dark ? 'dark' : 'default'});
        const out = document.getElementById('out');
        out.style.cssText = '';
        const {svg} = await mermaid.render('g' + Date.now(), src);
        out.innerHTML = svg;
        const el = out.firstElementChild, vb = el.viewBox.baseVal;
        el.setAttribute('width', vb.width); el.setAttribute('height', vb.height); el.style.maxWidth = 'none';
        return [Math.ceil(vb.width) + 8, Math.ceil(vb.height) + 8];
        """
        queue.append((js, ["src": source, "dark": dark], done, nil))
        next()
    }

    /// SVG file to image. The SVG goes into an <img> tag, so scripts inside the file cannot run.
    func renderSVG(_ data: Data, done: @escaping (UIImage?) -> Void) {
        let js = """
        const img = new Image();
        img.src = 'data:image/svg+xml;base64,' + b64;
        await img.decode();
        const w = img.naturalWidth || 300, h = img.naturalHeight || 150;
        img.width = w; img.height = h; img.style.display = 'block';
        document.getElementById('out').style.cssText = '';
        document.getElementById('out').replaceChildren(img);
        return [w + 8, h + 8];
        """
        queue.append((js, ["b64": data.base64EncodedString()], done, nil))
        next()
    }

    /// Loads MathJax the first time a formula needs it (2 MB of script).
    static let loadMath = """
        if (!window.mathReady) window.mathReady = new Promise((ok, bad) => {
            window.MathJax = {svg: {fontCache: 'none'}, startup: {typeset: false, ready() { MathJax.startup.defaultReady(); MathJax.startup.promise.then(ok); }}};
            const s = document.createElement('script'); s.src = 'mathjax-tex-svg.js'; s.onerror = bad; document.head.appendChild(s);
        });
        await window.mathReady;

        """

    /// LaTeX to a black picture at the text size. The picture knows its baseline (`baselineOffsetFromBottom`).
    func renderMath(_ tex: String, display: Bool, size: CGFloat, done: @escaping (UIImage?) -> Void) {
        let js = Mermaid.loadMath + """
        const out = document.getElementById('out');
        out.style.cssText = 'padding:1px;color:#000;font-size:' + size + 'px';
        const svg = MathJax.tex2svg(src, {display: display}).querySelector('svg');
        out.replaceChildren(svg);
        const depth = -parseFloat(svg.style.verticalAlign || '0');
        svg.style.display = 'block';
        const r = svg.getBoundingClientRect(), ex = r.height / parseFloat(svg.getAttribute('height'));
        return [Math.ceil(r.width) + 2, Math.ceil(r.height) + 2, depth * ex + 1 + Math.ceil(r.height) - r.height];
        """
        queue.append((js, ["src": tex, "display": display, "size": Double(size)], done, nil))
        next()
    }

    /// Runs script in the hidden page and gives its result back. For the export.
    func run(_ js: String, _ args: [String: Any], done: @escaping (Any?) -> Void) {
        queue.append((js, args, { _ in }, done))
        next()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        next()
    }

    private func next() {
        guard ready, !busy, !queue.isEmpty else { return }
        if web.window == nil {
            // The web view must be in a window to run. It sits behind the app's content.
            guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
            window.insertSubview(web, at: 0)
        }
        busy = true
        let job = queue.removeFirst()
        let finish: (UIImage?) -> Void = { [weak self] image in
            job.done(image)
            self?.busy = false
            self?.next()
        }
        web.callAsyncJavaScript(job.js, arguments: job.args, in: nil, in: .page) { [weak self] result in
            if let raw = job.raw {
                if case .failure(let error) = result { NSLog("Export script failed: %@", "\(error)") }
                raw(try? result.get())
                return finish(nil)
            }
            guard let self, case .success(let value) = result, let wh = value as? [Double], wh.count >= 2, wh[0] > 0, wh[1] > 0 else { return finish(nil) }
            // PDF capture, not a view snapshot: it does not depend on the web view's size or position.
            let config = WKPDFConfiguration()
            config.rect = CGRect(x: 0, y: 0, width: wh[0], height: wh[1])
            self.web.createPDF(configuration: config) { result in
                guard case .success(let data) = result, let provider = CGDataProvider(data: data as CFData),
                      let page = CGPDFDocument(provider)?.page(at: 1) else { return finish(nil) }
                let box = page.getBoxRect(.mediaBox)
                let image = UIGraphicsImageRenderer(size: box.size).image { ctx in
                    ctx.cgContext.translateBy(x: 0, y: box.height)
                    ctx.cgContext.scaleBy(x: 1, y: -1)
                    ctx.cgContext.drawPDFPage(page)
                }
                finish(wh.count > 2 ? image.withBaselineOffset(fromBottom: wh[2]) : image)
            }
        }
    }
}
