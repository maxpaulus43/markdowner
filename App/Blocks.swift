import UIKit
import WebKit
import ImageIO

/// Makes the overlay views for tables, images and Mermaid diagrams, and knows their heights.
/// To add a block type: add a case to `BlockKind`, then handle it in `height` and `view`.
final class BlockHost {
    var baseURL: URL?
    var onResize: ((String) -> Void)?
    var onTap: ((UIView) -> Void)?

    private let styler: MarkdownStyler
    private var tables: [String: TableView.Layout] = [:]
    private var sizes: [String: CGSize] = [:]
    private var failed = Set<String>()
    private var loading = Set<String>()
    private let images = NSCache<NSString, UIImage>()

    init(styler: MarkdownStyler) { self.styler = styler }

    func height(for block: Block, width: CGFloat) -> CGFloat {
        switch block.kind {
        case .table(let data): return tableLayout(block.key, data).size.height + 12
        case .image:
            guard let s = sizes[block.key], s.width > 0 else { return failed.contains(block.key) ? 44 : 120 }
            return s.height * min(1, width / s.width) + 12
        case .mermaid:
            guard let s = sizes[block.key] else { return failed.contains(block.key) ? 44 : 120 }
            return s.height + 12
        }
    }

    func view(for block: Block, width: CGFloat, traits: UITraitCollection) -> UIView {
        let h = height(for: block, width: width)
        let container = TapView(frame: CGRect(x: 0, y: 0, width: width, height: h))
        container.action = { [weak self, weak container] in if let container { self?.onTap?(container) } }
        let content = CGRect(x: 0, y: 6, width: width, height: h - 12)
        let dark = traits.userInterfaceStyle == .dark

        switch block.kind {
        case .table(let data):
            let table = TableView(layout: tableLayout(block.key, data))
            container.addSubview(scroller(table, frame: content))
            container.accessibilityLabel = "Table. " + data.header.joined(separator: ", ")

        case .image(let source, let alt):
            if let image = images.object(forKey: block.key as NSString), let s = sizes[block.key] {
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

        case .mermaid(let source):
            let cacheKey = block.key + (dark ? "#dark" : "#light")
            if let image = images.object(forKey: cacheKey as NSString) {
                container.addSubview(scroller(UIImageView(image: image), frame: content))
            } else if failed.contains(block.key) {
                container.addSubview(placeholder("Diagram has an error. Tap to edit.", frame: content))
            } else {
                container.addSubview(placeholder("Drawing diagram…", frame: content))
                guard loading.insert(cacheKey).inserted else { break }
                Mermaid.shared.render(source, dark: dark) { [weak self] image in
                    guard let self else { return }
                    self.loading.remove(cacheKey)
                    if let image { self.images.setObject(image, forKey: cacheKey as NSString); self.sizes[block.key] = image.size }
                    else { self.failed.insert(block.key) }
                    self.onResize?(block.key)
                }
            }
            container.accessibilityLabel = "Diagram"
        }
        container.isAccessibilityElement = true
        return container
    }

    private func tableLayout(_ key: String, _ data: TableData) -> TableView.Layout {
        if let l = tables[key] { return l }
        let l = TableView.Layout(data, styler: styler)
        tables[key] = l
        return l
    }

    private func scroller(_ content: UIView, frame: CGRect) -> UIScrollView {
        let sv = UIScrollView(frame: frame)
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
        label.backgroundColor = .secondarySystemBackground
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
            let src = remote != nil ? (try? Data(contentsOf: url)).flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }
                                    : CGImageSourceCreateWithURL(url as CFURL, nil)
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
            }
            DispatchQueue.main.async {
                self.loading.remove(key)
                if let image { self.images.setObject(image, forKey: key as NSString); self.sizes[key] = natural }
                else { self.failed.insert(key) }
                self.onResize?(key)
            }
        }
    }
}

private final class TapView: UIView {
    var action: (() -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap)))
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

        init(_ data: TableData, styler: MarkdownStyler) {
            let rows = [data.header] + data.rows
            let cols = rows.map(\.count).max() ?? 0
            colW = Array(repeating: 0, count: cols)
            let box = CGSize(width: 260, height: CGFloat.greatestFiniteMagnitude)
            for (r, row) in rows.enumerated() {
                var out: [NSAttributedString] = []
                for c in 0..<cols {
                    let s = NSMutableAttributedString(attributedString: styler.render(c < row.count ? row[c] : ""))
                    let all = NSRange(location: 0, length: s.length)
                    let ps = NSMutableParagraphStyle()
                    ps.alignment = c < data.alignments.count ? data.alignments[c] : .left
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
                rowH.append(h + Layout.pad.height * 2)
            }
            size = CGSize(width: colW.reduce(0, +) + 1, height: rowH.reduce(0, +) + 1)
        }
    }

    private let table: Layout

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
                    (r == 0 ? UIColor.secondarySystemBackground : UIColor.secondarySystemBackground.withAlphaComponent(0.4)).setFill()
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
    private var queue: [(source: String, dark: Bool, done: (UIImage?) -> Void)] = []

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
        queue.append((source, dark, done))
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
        let js = """
        mermaid.initialize({startOnLoad: false, securityLevel: 'strict', theme: dark ? 'dark' : 'default'});
        const out = document.getElementById('out');
        const {svg} = await mermaid.render('g' + Date.now(), src);
        out.innerHTML = svg;
        const el = out.firstElementChild, vb = el.viewBox.baseVal;
        el.setAttribute('width', vb.width); el.setAttribute('height', vb.height); el.style.maxWidth = 'none';
        return [Math.ceil(vb.width) + 8, Math.ceil(vb.height) + 8];
        """
        web.callAsyncJavaScript(js, arguments: ["src": job.source, "dark": job.dark], in: nil, in: .page) { [weak self] result in
            guard let self, case .success(let value) = result, let wh = value as? [Double], wh.count == 2, wh[0] > 0, wh[1] > 0 else { return finish(nil) }
            // PDF capture, not a view snapshot: it does not depend on the web view's size or position.
            let config = WKPDFConfiguration()
            config.rect = CGRect(x: 0, y: 0, width: wh[0], height: wh[1])
            self.web.createPDF(configuration: config) { result in
                guard case .success(let data) = result, let provider = CGDataProvider(data: data as CFData),
                      let page = CGPDFDocument(provider)?.page(at: 1) else { return finish(nil) }
                let box = page.getBoxRect(.mediaBox)
                finish(UIGraphicsImageRenderer(size: box.size).image { ctx in
                    ctx.cgContext.translateBy(x: 0, y: box.height)
                    ctx.cgContext.scaleBy(x: 1, y: -1)
                    ctx.cgContext.drawPDFPage(page)
                })
            }
        }
    }
}
