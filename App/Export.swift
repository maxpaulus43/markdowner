import UIKit
import WebKit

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
    const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;');
    return '<!doctype html>\\n<html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>' + esc(title) + '</title><style>' + css + '</style></head><body>\\n' + html + '\\n</body></html>\\n';
    """

    /// The note as one HTML file. Local pictures go into the file. `done` runs on the main queue.
    /// ponytail: a note with many large photos makes a large file. Downsample the pictures here if that hurts.
    static func html(markdown: String, title: String, baseURL: URL?, done: @escaping (String?) -> Void) {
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
                Mermaid.shared.run(js, ["src": markdown, "title": title, "images": images, "css": css]) { done($0 as? String) }
            }
        }
    }

    /// HTML to PDF pages (US Letter where the region uses it, A4 in all other regions).
    static func pdf(html: String, done: @escaping (Data?) -> Void) {
        let maker = PDFMaker(done)
        PDFMaker.current = maker
        maker.start(html)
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
    private var web: WKWebView?
    private let paper = Locale.current.measurementSystem == .us ? CGRect(x: 0, y: 0, width: 612, height: 792) : CGRect(x: 0, y: 0, width: 595, height: 842)

    init(_ done: @escaping (Data?) -> Void) { self.done = done }

    func start(_ html: String) {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false // the file is finished; nothing in it must run
        let web = WKWebView(frame: paper.insetBy(dx: 48, dy: 54), configuration: config)
        web.navigationDelegate = self
        web.isUserInteractionEnabled = false
        // The web view must be in a window to draw. It sits behind the app's content.
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.insertSubview(web, at: 0)
        self.web = web
        web.loadHTMLString(html, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // A short wait: the pictures inside the file decode after the load.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [self] in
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
