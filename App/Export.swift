import UIKit
import WebKit
import zlib

/// Export of a note: markdown to one HTML file (pictures, diagrams and formulas are inside the file), and HTML to PDF pages.
/// The hidden web view of `Mermaid` does the work with marked, Mermaid and MathJax. All offline.
enum Export {
    static let css = """
    body{font:16px/1.55 -apple-system,BlinkMacSystemFont,"Segoe UI",Helvetica,Arial,sans-serif;color:#1f2328;background:#fff;max-width:760px;margin:0 auto;padding:24px}
    h1,h2{border-bottom:1px solid #d8dee4;padding-bottom:.3em}h1,h2,h3,h4,h5,h6{line-height:1.25;margin:1.4em 0 .6em}
    a{color:#0969da}img,svg{max-width:100%}img{height:auto}
    code{font:85% ui-monospace,SFMono-Regular,Menlo,monospace;background:#f0f1f3;padding:.15em .35em;border-radius:5px}
    pre{background:#f6f8fa;padding:14px;border-radius:8px;overflow:auto}pre code{background:none;padding:0;font-size:13px}
    table{border-collapse:collapse;display:block;overflow:auto}th,td{border:1px solid #d0d7de;padding:6px 12px}th{background:#f6f8fa}
    blockquote{margin:1em 0;padding:0 1em;color:#59636e;border-left:4px solid #d0d7de}
    hr{border:0;border-top:2px solid #d8dee4;margin:1.5em 0}
    ul.tasks,li.task{list-style:none}ul.tasks{padding-left:1.2em}
    .math-block{display:block;text-align:center;margin:1em 0;overflow:auto}.diagram{text-align:center;margin:1em 0}
    .alert{color:inherit}.alert-title{display:block;font-weight:600}
    .note{border-color:#0969da}.note .alert-title{color:#0969da}.tip{border-color:#1a7f37}.tip .alert-title{color:#1a7f37}
    .important{border-color:#8250df}.important .alert-title{color:#8250df}.warning{border-color:#9a6700}.warning .alert-title{color:#9a6700}
    .caution{border-color:#cf222e}.caution .alert-title{color:#cf222e}
    @media print{body{max-width:none;padding:0}pre,table,img,svg,blockquote{break-inside:avoid}pre{white-space:pre-wrap}h1,h2,h3{break-after:avoid}}
    """

    /// Math goes out of the text before marked reads it, and comes back as SVG after. Code is left alone.
    /// The `$...$` pattern is the same as `MarkdownStyler.inlineMath`.
    private static let script = """
    const load = (file) => new Promise((ok, bad) => { const s = document.createElement('script'); s.src = file; s.onload = ok; s.onerror = bad; document.head.appendChild(s); });
    if (!window.marked) await load('marked.min.js');
    const math = [];
    const keep = (tex, display) => { math.push([tex, display]); return '@@MATH' + (math.length - 1) + '@@'; };
    const text = src.replace(/(^|\\n)[ \\t]*(```|~~~)[^\\n]*\\n[\\s\\S]*?\\n[ \\t]*\\2[^\\n]*(?=\\n|$)|`[^`\\n]+`|\\$\\$([\\s\\S]+?)\\$\\$|(?<![\\\\$\\w])\\$(?!\\s)([^$`\\n]+?)(?<!\\s)\\$(?![\\d$])/g,
        (m, a, b, block, inline) => block !== undefined ? keep(block, true) : inline !== undefined ? keep(inline, false) : m);
    const t = document.createElement('template');
    t.innerHTML = marked.parse(text, {gfm: true});
    const root = t.content;
    // A note from another person can hold script. It must not run here or in the file.
    root.querySelectorAll('script,iframe,object,embed,link,style,meta,base,form').forEach(e => e.remove());
    root.querySelectorAll('*').forEach(e => { for (const a of [...e.attributes]) if (/^on/i.test(a.name) || /^\\s*javascript:/i.test(a.value)) e.removeAttribute(a.name); });

    for (const h of root.querySelectorAll('h1,h2,h3,h4,h5,h6')) h.id = h.textContent.trim().toLowerCase().replace(/[^\\w\\- ]/g, '').replace(/ /g, '-');
    for (const img of root.querySelectorAll('img')) { const d = images[img.getAttribute('src')]; if (d) img.setAttribute('src', d); }
    for (const box of root.querySelectorAll('li > input[type=checkbox]')) { box.parentElement.className = 'task'; box.parentElement.parentElement.className = 'tasks'; }
    for (const q of root.querySelectorAll('blockquote')) {
        const p = q.querySelector('p'), m = p && p.innerHTML.match(/^\\s*\\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\\]\\s*(<br>)?/i);
        if (!m) continue;
        q.className = 'alert ' + m[1].toLowerCase();
        p.innerHTML = '<span class="alert-title">' + m[1][0].toUpperCase() + m[1].slice(1).toLowerCase() + '</span>' + p.innerHTML.slice(m[0].length);
    }
    let n = 0;
    for (const code of root.querySelectorAll('pre > code.language-mermaid')) {
        try {
            mermaid.initialize({startOnLoad: false, securityLevel: 'strict', theme: 'default'});
            const {svg} = await mermaid.render('d' + Date.now() + '-' + (n++), code.textContent);
            const d = document.createElement('div'); d.className = 'diagram'; d.innerHTML = svg;
            code.parentElement.replaceWith(d);
        } catch (e) {}
    }
    for (const code of root.querySelectorAll('pre > code.language-math')) {
        const s = document.createElement('p'); s.textContent = keep(code.textContent, true);
        code.parentElement.replaceWith(s);
    }
    let html = t.innerHTML;
    if (math.length) {
        MATHJAX
        html = html.replace(/@@MATH(\\d+)@@/g, (m, i) => {
            const [tex, display] = math[+i], svg = MathJax.tex2svg(tex, {display: display}).querySelector('svg').outerHTML;
            return display ? '<span class="math-block">' + svg + '</span>' : svg;
        });
    }
    if (book) {
        // EPUB wants strict XML. XMLSerializer writes it. The contents page lists the headings.
        const xml = (d) => '<?xml version="1.0" encoding="utf-8"?>\\n' + new XMLSerializer().serializeToString(d);
        const d = document.implementation.createHTMLDocument(title);
        d.body.innerHTML = html;
        const st = d.createElement('style'); st.textContent = css; d.head.appendChild(st);
        const n = document.implementation.createHTMLDocument(title);
        n.body.innerHTML = '<nav><ol></ol></nav>';
        n.querySelector('nav').setAttributeNS('http://www.idpf.org/2007/ops', 'epub:type', 'toc');
        const add = (href, text) => { const li = n.createElement('li'), a = n.createElement('a'); a.setAttribute('href', href); a.textContent = text; li.appendChild(a); n.querySelector('ol').appendChild(li); };
        const heads = [...d.querySelectorAll('h1,h2,h3')].filter(h => h.id && h.textContent.trim());
        heads.forEach(h => add('note.xhtml#' + h.id, h.textContent.trim()));
        if (!heads.length) add('note.xhtml', title);
        return {page: xml(d), nav: xml(n)};
    }
    const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;');
    return '<!doctype html>\\n<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>' + esc(title) + '</title><style>' + css + '</style></head><body>\\n' + html + '\\n</body></html>\\n';
    """

    /// The note as one HTML file. Local pictures go into the file. `done` runs on the main queue.
    /// ponytail: a note with many large photos makes a large file. Downsample the pictures here if that hurts.
    static func html(markdown: String, title: String, baseURL: URL?, done: @escaping (String?) -> Void) {
        render(markdown, title, baseURL, book: false) { done($0 as? String) }
    }

    /// The note as an EPUB book: one page, a contents page with the headings, pictures inside the page.
    /// ponytail: one page for the whole note and pictures as data in the page. Make one file for each chapter and each picture if a reader app is slow with a long note.
    static func epub(markdown: String, title: String, baseURL: URL?, done: @escaping (Data?) -> Void) {
        render(markdown, title, baseURL, book: true) { result in
            guard let r = result as? [String: String], let page = r["page"], let nav = r["nav"] else { return done(nil) }
            let name = title.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            let opf = """
            <?xml version="1.0" encoding="utf-8"?>
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
            <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">urn:uuid:\(UUID().uuidString)</dc:identifier><dc:title>\(name)</dc:title><dc:language>\(Locale.current.language.languageCode?.identifier ?? "en")</dc:language><meta property="dcterms:modified">\(ISO8601DateFormatter().string(from: Date()))</meta></metadata>
            <manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/><item id="note" href="note.xhtml" media-type="application/xhtml+xml"\(page.contains("<svg") ? " properties=\"svg\"" : "")/></manifest>
            <spine><itemref idref="note"/></spine>
            </package>
            """
            let container = "<?xml version=\"1.0\"?><container version=\"1.0\" xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"content.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>"
            done(zip([("mimetype", "application/epub+zip"), ("META-INF/container.xml", container), ("content.opf", opf), ("nav.xhtml", nav), ("note.xhtml", page)].map { ($0, Data($1.utf8)) }))
        }
    }

    /// A zip file. The first file has no compression: EPUB needs that for its `mimetype` file.
    /// ponytail: no zip64, so 4 GB and 65535 files at most.
    static func zip(_ files: [(name: String, data: Data)]) -> Data {
        var out = Data(), list = Data()
        func le<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
        for (i, f) in files.enumerated() {
            let packed = i == 0 ? nil : try? (f.data as NSData).compressed(using: .zlib) as Data // raw deflate, as zip wants it
            let crc = f.data.withUnsafeBytes { UInt32(crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, UInt32($0.count))) }
            // version 20, UTF-8 names, method, no time, date 1980-01-01, check sum, sizes, name length, no extra field
            let head = le(UInt16(20)) + le(UInt16(0x0800)) + le(UInt16(packed == nil ? 0 : 8)) + le(UInt16(0)) + le(UInt16(0x21))
                + le(crc) + le(UInt32((packed ?? f.data).count)) + le(UInt32(f.data.count)) + le(UInt16(f.name.utf8.count)) + le(UInt16(0))
            list += le(UInt32(0x02014b50)) + le(UInt16(20)) + head + Data(count: 10) + le(UInt32(out.count)) + Data(f.name.utf8)
            out += le(UInt32(0x04034b50)) + head + Data(f.name.utf8) + (packed ?? f.data)
        }
        let n = UInt16(files.count)
        return out + list + le(UInt32(0x06054b50)) + Data(count: 4) + le(n) + le(n) + le(UInt32(list.count)) + le(UInt32(out.count)) + le(UInt16(0))
    }

    /// The clipboard item for "Copy as Rich Text": the HTML, and the markdown for apps that take only plain text.
    /// ponytail: no RTF. Add it (NSAttributedString from the HTML) if an app pastes the plain text.
    static func rich(html: String, markdown: String) -> [String: Any] {
        ["public.html": Data(html.utf8), "public.utf8-plain-text": markdown]
    }

    private static func render(_ markdown: String, _ title: String, _ baseURL: URL?, book: Bool, done: @escaping (Any?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            var images: [String: String] = [:]
            let types = ["png": "png", "jpg": "jpeg", "jpeg": "jpeg", "gif": "gif", "webp": "webp", "svg": "svg+xml", "heic": "heic"]
            let re = try! NSRegularExpression(pattern: "!\\[[^\\]]*\\]\\(<?([^)\\s>]+)|<img[^>]*\\ssrc=[\"']([^\"']+)")
            for m in re.matches(in: markdown, range: NSRange(location: 0, length: (markdown as NSString).length)) {
                let r = m.range(at: 1).location != NSNotFound ? m.range(at: 1) : m.range(at: 2)
                let src = (markdown as NSString).substring(with: r)
                guard images[src] == nil, URL(string: src)?.scheme == nil else { continue } // pictures on the web stay links
                let url = URL(fileURLWithPath: src.removingPercentEncoding ?? src, relativeTo: baseURL)
                guard let type = types[url.pathExtension.lowercased()], let data = try? Data(contentsOf: url) else { continue }
                images[src] = "data:image/\(type);base64," + data.base64EncodedString()
            }
            DispatchQueue.main.async {
                let js = script.replacingOccurrences(of: "MATHJAX", with: Mermaid.loadMath)
                Mermaid.shared.run(js, ["src": markdown, "title": title, "images": images, "css": css, "book": book], done: done)
            }
        }
    }

    /// HTML to PDF pages (US Letter where the region uses it, A4 in all other regions).
    static func pdf(html: String, done: @escaping (Data?) -> Void) {
        let maker = PDFMaker(done)
        PDFMaker.current = maker
        maker.start(html)
    }

    /// HTML to one long picture, 640 points wide.
    /// ponytail: 16000 points high at most (the rest is cut) and about 16 million pixels (a long note gets a less sharp picture). Make more than one picture if that hurts.
    static func image(html: String, done: @escaping (UIImage?) -> Void) {
        let maker = PDFMaker { _ in }
        maker.picture = done
        PDFMaker.current = maker
        maker.start(html.replacingOccurrences(of: "<img ", with: "<img decoding=\"sync\" ")) // if not, a large picture is not drawn yet when the snapshot comes
    }
}

private final class PDFMaker: NSObject, WKNavigationDelegate {
    static var current: PDFMaker? // keeps the object alive during the work

    private final class Renderer: UIPrintPageRenderer {
        var paper = CGRect.zero
        override var paperRect: CGRect { paper }
        override var printableRect: CGRect { paper.insetBy(dx: 48, dy: 54) }
    }

    private let done: (Data?) -> Void
    var picture: ((UIImage?) -> Void)? // set: make one long picture, not PDF pages
    private var web: WKWebView?
    private let paper = Locale.current.measurementSystem == .us ? CGRect(x: 0, y: 0, width: 612, height: 792) : CGRect(x: 0, y: 0, width: 595, height: 842)

    init(_ done: @escaping (Data?) -> Void) { self.done = done }

    func start(_ html: String) {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false // the file is finished; nothing in it must run
        let web = WKWebView(frame: picture == nil ? paper.insetBy(dx: 48, dy: 54) : CGRect(x: 0, y: 0, width: 640, height: 800), configuration: config)
        web.navigationDelegate = self
        web.isUserInteractionEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never // no gap for the status bar in the picture
        // The web view must be in a window to draw. It sits behind the app's content.
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.insertSubview(web, at: 0)
        self.web = web
        web.loadHTMLString(html, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // A short wait: the pictures inside the file decode after the load.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in
            if let picture {
                // The web view gets the height of the page, then it can draw all of it.
                let size = CGSize(width: 640, height: min(webView.scrollView.contentSize.height, 16000)), scale = webView.traitCollection.displayScale
                webView.frame.size = size
                let shot = WKSnapshotConfiguration()
                shot.rect = CGRect(origin: .zero, size: size)
                shot.snapshotWidth = NSNumber(value: Double(size.width * min(1, (16_000_000 / (size.width * size.height * scale * scale)).squareRoot())))
                // A wait again: the web view must draw the new part first.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    webView.takeSnapshot(with: shot) { [self] image, _ in
                        finish(nil)
                        picture(image)
                    }
                }
                return
            }
            let renderer = Renderer()
            renderer.paper = paper
            renderer.addPrintFormatter(webView.viewPrintFormatter(), startingAtPageAt: 0)
            let data = NSMutableData()
            UIGraphicsBeginPDFContextToData(data, paper, nil)
            renderer.prepare(forDrawingPages: NSRange(location: 0, length: renderer.numberOfPages))
            for i in 0..<renderer.numberOfPages {
                UIGraphicsBeginPDFPage()
                renderer.drawPage(at: i, in: UIGraphicsGetPDFContextBounds())
            }
            UIGraphicsEndPDFContext()
            finish(data.length > 0 ? data as Data : nil)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(nil) }

    private func finish(_ data: Data?) {
        web?.removeFromSuperview()
        web = nil
        PDFMaker.current = nil
        done(data)
    }
}
