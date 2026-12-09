import UIKit
import Markdown

// Turns markdown source into: attribute ranges, hideable marker spans, overlay blocks, headings.
// The source text is never changed. Hiding = tiny clear font.

extension NSAttributedString.Key {
    static let mdDecoration = NSAttributedString.Key("mdDecoration")
    /// On the first character of a hidden inline formula: its picture (`UIImage`).
    static let mdMath = NSAttributedString.Key("mdMath")
    static let mdLink = NSAttributedString.Key("mdLink")
    /// "dot", "todo" or "done". The layout fragment draws a bullet or a box on top of this character.
    static let mdBullet = NSAttributedString.Key("mdBullet")
}

enum Decoration: Equatable { case code, quote(UIColor), rule }

struct Theme {
    var size: CGFloat = UIFont.preferredFont(forTextStyle: .body).pointSize * Settings.textScale
    var design = Settings.design
    var livePreview = Settings.livePreview
    /// Tables stay a grid while you edit them. Off: a table becomes raw text when the cursor enters it.
    var richTables = Settings.richTables && Settings.livePreview && !Settings.readOnly
    var family = Settings.fontFamily
    var text = Look.color(.text)
    var heading = Look.color(.heading)
    var bold = Look.color(.bold)
    /// The weight of text that is not bold (`UIFont.Weight`, 0 = regular).
    var weight = UIFont.Weight(Settings.textWeight)
    var marker = Look.marker
    var link = Look.color(.link)
    var quote = Look.color(.quote)
    var codeBackground = Look.color(.code)
    var codeText = Look.color(.codeText)
    var headingScale: [CGFloat] = [1.7, 1.45, 1.25, 1.1, 1, 1]

    func font(size: CGFloat? = nil, bold: Bool = false, italic: Bool = false, mono: Bool = false) -> UIFont {
        let s = size ?? self.size
        var f = mono ? UIFont.monospacedSystemFont(ofSize: s * 0.9, weight: bold ? .bold : weight)
                     : UIFont.systemFont(ofSize: s, weight: bold ? .bold : weight)
        var traits: UIFontDescriptor.SymbolicTraits = italic ? .traitItalic : []
        if !mono, !family.isEmpty {
            // ponytail: iOS takes the nearest weight that the family has. Many families have regular and bold only.
            f = UIFont(descriptor: UIFontDescriptor(fontAttributes: [.family: family, .traits: [UIFontDescriptor.TraitKey.weight: bold ? UIFont.Weight.bold : weight]]), size: s)
            if bold { traits.insert(.traitBold) }
        } else if !mono, design != .default, let d = f.fontDescriptor.withDesign(design) { f = UIFont(descriptor: d, size: 0) }
        if !traits.isEmpty, let d = f.fontDescriptor.withSymbolicTraits(f.fontDescriptor.symbolicTraits.union(traits)) {
            f = UIFont(descriptor: d, size: 0)
        }
        return f
    }
    /// A little air between the lines of a paragraph.
    var lineGap: CGFloat { size * Settings.lineGap }
    var base: [NSAttributedString.Key: Any] {
        let ps = NSMutableParagraphStyle()
        ps.lineSpacing = lineGap
        return [.font: font(), .foregroundColor: text, .paragraphStyle: ps]
    }
    static let hidden: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 0.1), .foregroundColor: UIColor.clear]
}

/// `math`: the LaTeX source of an inline formula. Its marker is the whole `$...$` text; a picture takes its place.
struct Span { let reveal: NSRange; let markers: [NSRange]; var math: String? = nil }

enum BlockKind {
    case table(TableModel)
    case image(source: String, alt: String)
    case mermaid(String)
    case math(String)
    case code(text: String, language: String?)
}

/// `inline`: a picture in a line that also has text. Only its own text hides, and its view sits below that line.
struct Block { let range: NSRange; let kind: BlockKind; let key: String; var inline = false }

struct HeadingInfo { let level: Int; let title: String; let location: Int }

struct StyledDoc {
    var ops: [(range: NSRange, attrs: [NSAttributedString.Key: Any])] = []
    var spans: [Span] = []
    var blocks: [Block] = []
    var headings: [HeadingInfo] = []
    var textLength = 0
    var topLevel: [NSRange] = []
    /// True when the last block can swallow text after it (code fence with no end, HTML block).
    var openEnded = false

    mutating func shift(by n: Int) {
        func m(_ r: NSRange) -> NSRange { NSRange(location: r.location + n, length: r.length) }
        ops = ops.map { (m($0.range), $0.attrs) }
        spans = spans.map { Span(reveal: m($0.reveal), markers: $0.markers.map(m), math: $0.math) }
        blocks = blocks.map { Block(range: m($0.range), kind: $0.kind, key: $0.key, inline: $0.inline) }
        headings = headings.map { HeadingInfo(level: $0.level, title: $0.title, location: $0.location + n) }
        topLevel = topLevel.map(m)
    }

    /// Replaces everything inside `old` with `part`. Moves everything after it by `delta`.
    mutating func replace(_ old: NSRange, with part: StyledDoc, delta: Int) {
        let reachesEnd = NSMaxRange(old) >= textLength
        var tail = self
        tail.ops = ops.filter { $0.range.location >= NSMaxRange(old) }
        tail.spans = spans.filter { $0.reveal.location >= NSMaxRange(old) }
        tail.blocks = blocks.filter { $0.range.location >= NSMaxRange(old) }
        tail.headings = headings.filter { $0.location >= NSMaxRange(old) }
        tail.topLevel = topLevel.filter { $0.location >= NSMaxRange(old) }
        tail.shift(by: delta)
        ops = ops.filter { $0.range.location < old.location } + part.ops + tail.ops
        spans = spans.filter { $0.reveal.location < old.location } + part.spans + tail.spans
        blocks = blocks.filter { $0.range.location < old.location } + part.blocks + tail.blocks
        headings = headings.filter { $0.location < old.location } + part.headings + tail.headings
        topLevel = topLevel.filter { $0.location < old.location } + part.topLevel + tail.topLevel
        textLength += delta
        if reachesEnd { openEnded = part.openEnded }
    }

    /// Re-applies all attributes inside `range`. `revealed` says if the cursor is in a span or block.
    func apply(to storage: NSMutableAttributedString, in range: NSRange, theme: Theme,
               revealed: (NSRange) -> Bool, blockRevealed: ((Block) -> Bool)? = nil,
               mathImage: ((String) -> UIImage?)? = nil, blockHeight: (Block) -> CGFloat) {
        storage.setAttributes(theme.base, range: range)
        for op in ops {
            let r = NSIntersectionRange(op.range, range)
            if r.length > 0 { storage.addAttributes(op.attrs, range: r) }
        }
        for span in spans where NSIntersectionRange(span.reveal, range).length > 0 && !revealed(span.reveal) {
            // A formula with no picture yet stays raw text.
            let image = span.math.flatMap { mathImage?($0) }
            if span.math != nil && image == nil { continue }
            for m in span.markers {
                let r = NSIntersectionRange(m, range)
                if r.length > 0 { storage.addAttributes(Theme.hidden, range: r) }
            }
            guard let image, NSLocationInRange(span.reveal.location, range) else { continue }
            // The first "$" makes the room: its kern is the width of the picture. `DecoratedFragment` draws the picture there.
            var attrs: [NSAttributedString.Key: Any] = [.mdMath: image, .kern: image.size.width]
            let f = theme.font(), depth = image.baselineOffsetFromBottom ?? 0
            let k = max((image.size.height - depth) / f.ascender, depth / -f.descender)
            if k > 1 {
                // A tall formula: a larger (invisible) "$" makes the line taller.
                let big = theme.font(size: theme.size * k)
                attrs[.font] = big
                attrs[.kern] = image.size.width - ("$" as NSString).size(withAttributes: [.font: big]).width
            }
            storage.addAttributes(attrs, range: NSRange(location: span.reveal.location, length: 1))
        }
        let ns = storage.string as NSString
        for block in blocks where NSIntersectionRange(block.range, range).length > 0 && NSMaxRange(block.range) <= ns.length && !(blockRevealed?(block) ?? revealed(block.range)) {
            // First line reserves the height of the overlay view. The other lines collapse.
            // Whole lines: a block inside a list has spaces before it, and the line height comes from the first character of the line.
            let first = ns.lineRange(for: NSRange(location: block.range.location, length: 0))
            let lines = ns.lineRange(for: block.range)
            let tall = NSMutableParagraphStyle(), flat = NSMutableParagraphStyle()
            let h = blockHeight(block)
            if block.inline {
                // The line keeps its text. The room for the picture is below the line.
                // ponytail: a picture in the middle of a sentence also shows below the line. Draw it in the line (as a formula) if users want that.
                storage.addAttributes(Theme.hidden, range: block.range)
                let ps = (storage.attribute(.paragraphStyle, at: first.location, effectiveRange: nil) as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
                ps.paragraphSpacing += h
                storage.addAttribute(.paragraphStyle, value: ps, range: first)
                continue
            }
            tall.minimumLineHeight = h; tall.maximumLineHeight = h
            flat.maximumLineHeight = 0.01
            storage.addAttributes(Theme.hidden, range: block.range)
            storage.removeAttribute(.mdDecoration, range: block.range)
            storage.addAttribute(.paragraphStyle, value: flat, range: lines)
            storage.addAttribute(.paragraphStyle, value: tall, range: first)
        }
    }
}

final class MarkdownStyler {
    let theme: Theme
    private var u: [UInt16] = []
    private var lineStarts: [Int] = [0]
    private var doc = StyledDoc()
    private var indentCache: [String: CGFloat] = [:]
    private lazy var todoKern: CGFloat = {
        let f: [NSAttributedString.Key: Any] = [.font: theme.font()]
        return (" " as NSString).size(withAttributes: f).width - ("x" as NSString).size(withAttributes: f).width
    }()

    /// `$x^2$`: no space inside the two `$`, no digit after the last one (so "$5 and $10" is not a formula).
    static let inlineMath = "(?<![\\\\$\\w])\\$(?!\\s)([^$`\\n]+?)(?<!\\s)\\$(?![\\d$])"

    /// Pictures for the formulas in `render` (table cells). Nil: the formula text stays.
    var mathImage: ((String) -> UIImage?)?

    init(theme: Theme = Theme()) { self.theme = theme }

    func style(_ source: String) -> StyledDoc {
        u = Array(source.utf16)
        lineStarts = [0]
        var i = 0
        while i < u.count {
            if u[i] == 10 { lineStarts.append(i + 1) }
            else if u[i] == 13 {
                if i + 1 < u.count, u[i + 1] == 10 { i += 1 }
                lineStarts.append(i + 1)
            }
            i += 1
        }
        doc = StyledDoc()
        doc.textLength = u.count
        var last: Markup?
        for child in Document(parsing: source).children {
            visit(child, Ctx(size: theme.size))
            if let r = range(child) { doc.topLevel.append(r); last = child }
        }
        if last is HTMLBlock { doc.openEnded = true }
        if last is CodeBlock, let r = doc.topLevel.last {
            let lines = lineRanges(in: r)
            if let first = lines.first, match("^[ \\t]*(```|~~~)", in: first) != nil {
                doc.openEnded = lines.count < 2 || match("^[ \\t]*(```|~~~)[ \\t]*$", in: lines[lines.count - 1]) == nil
            }
        }
        return doc
    }

    /// Restyles only the top-level blocks around an edit. `edited` is in the new text.
    /// Returns the range to re-apply, or nil when the caller must do a full `style`.
    /// ponytail: link reference definitions that change far-away links are not tracked. A full restyle on open fixes them.
    func update(_ doc: inout StyledDoc, text: NSString, edited: NSRange, delta: Int) -> NSRange? {
        let tl = doc.topLevel
        guard !tl.isEmpty, text.length == doc.textLength + delta else { return nil }
        let a = edited.location, oldEnd = max(a, NSMaxRange(edited) - delta)
        let first = tl.firstIndex { NSMaxRange($0) >= a } ?? tl.count - 1
        let last = tl.lastIndex { $0.location <= oldEnd } ?? 0
        // One more block on each side: an edit can join or split neighbours.
        let i0 = max(0, min(first, last) - 1), i1 = min(tl.count - 1, max(first, last) + 1)
        let start = i0 == 0 ? 0 : NSMaxRange(tl[i0 - 1])
        let end = i1 == tl.count - 1 ? doc.textLength : tl[i1 + 1].location
        guard end + delta >= start else { return nil }
        let region = NSRange(location: start, length: end + delta - start)
        var part = style(text.substring(with: region))
        if part.openEnded && NSMaxRange(region) < text.length { return nil }
        part.shift(by: start)
        doc.replace(NSRange(location: start, length: end - start), with: part, delta: delta)
        return region
    }

    /// Inline markdown to a finished attributed string (markers removed). Used for table cells.
    func render(_ source: String) -> NSAttributedString {
        let d = style(source)
        let out = NSMutableAttributedString(string: source)
        d.apply(to: out, in: NSRange(location: 0, length: out.length), theme: theme, revealed: { _ in true }, blockHeight: { _ in 0 })
        // From the end to the start: marks go away, a formula with a picture becomes that picture.
        var edits: [(range: NSRange, with: NSAttributedString?)] = []
        for span in d.spans {
            guard let tex = span.math else { edits += span.markers.map { ($0, nil) }; continue }
            guard let image = mathImage?(tex) else { continue } // no picture yet: the formula text stays
            let a = NSTextAttachment()
            a.image = image.withTintColor(theme.text, renderingMode: .alwaysOriginal)
            a.bounds = CGRect(x: 0, y: -(image.baselineOffsetFromBottom ?? 0), width: image.size.width, height: image.size.height)
            // The invisible character after the picture has the text font: the line keeps the height and baseline of a text line.
            let s = NSMutableAttributedString(attachment: a)
            s.append(NSAttributedString(string: "\u{200B}", attributes: theme.base))
            edits.append((span.reveal, s))
        }
        for e in edits.sorted(by: { $0.range.location > $1.range.location }) where NSMaxRange(e.range) <= out.length {
            if let s = e.with { out.replaceCharacters(in: e.range, with: s) } else { out.deleteCharacters(in: e.range) }
        }
        return out
    }

    // MARK: - Source positions

    /// cmark gives 1-based line and 1-based UTF-8 column. The text view needs UTF-16 offsets.
    private func offset(_ loc: SourceLocation) -> Int {
        guard loc.line >= 1, loc.line <= lineStarts.count else { return u.count }
        var i = lineStarts[loc.line - 1]
        let end = loc.line < lineStarts.count ? lineStarts[loc.line] : u.count
        var bytes = loc.column - 1
        while bytes > 0, i < end {
            let c = u[i]
            if c < 0x80 { bytes -= 1; i += 1 }
            else if c < 0x800 { bytes -= 2; i += 1 }
            else if UTF16.isLeadSurrogate(c) { bytes -= 4; i += 2 }
            else { bytes -= 3; i += 1 }
        }
        return min(i, end)
    }

    private func range(_ m: Markup?) -> NSRange? {
        guard let r = m?.range else { return nil }
        let lo = offset(r.lowerBound), hi = offset(r.upperBound)
        return hi > lo ? NSRange(location: lo, length: hi - lo) : nil
    }

    private func string(_ r: NSRange) -> String { String(utf16CodeUnits: Array(u[r.location..<NSMaxRange(r)]), count: r.length) }

    private func lineRanges(in r: NSRange) -> [NSRange] {
        var out: [NSRange] = []
        var lo = 0, hi = lineStarts.count - 1
        while lo < hi { let mid = (lo + hi + 1) / 2; if lineStarts[mid] <= r.location { lo = mid } else { hi = mid - 1 } }
        var line = lo
        while line < lineStarts.count, lineStarts[line] < NSMaxRange(r) {
            let start = max(lineStarts[line], r.location)
            var end = min(line + 1 < lineStarts.count ? lineStarts[line + 1] : u.count, NSMaxRange(r))
            while end > start, u[end - 1] == 10 || u[end - 1] == 13 { end -= 1 }
            out.append(NSRange(location: start, length: end - start))
            line += 1
        }
        return out
    }

    private func match(_ pattern: String, in r: NSRange) -> NSTextCheckingResult? {
        let s = string(r)
        let re = regexCache[pattern] ?? (try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive]))
        regexCache[pattern] = re
        return re.firstMatch(in: s, range: NSRange(location: 0, length: r.length))?.adjustingRanges(offset: r.location)
    }
    private var regexCache: [String: NSRegularExpression] = [:]

    // MARK: - Tree walk

    /// `tinted`: the text has its own color (heading, quote, link). Bold text keeps that color.
    private struct Ctx { var size: CGFloat; var bold = false; var italic = false; var mono = false; var tinted = false }

    private func font(_ c: Ctx) -> UIFont { theme.font(size: c.size, bold: c.bold, italic: c.italic, mono: c.mono) }

    private func add(_ r: NSRange, _ attrs: [NSAttributedString.Key: Any]) {
        if r.length > 0 { doc.ops.append((r, attrs)) }
    }

    private func addSpan(reveal: NSRange, markers: [NSRange]) {
        let ms = markers.filter { $0.length > 0 }
        guard !ms.isEmpty else { return }
        for m in ms { add(m, [.foregroundColor: theme.marker]) }
        doc.spans.append(Span(reveal: reveal, markers: ms))
    }

    private func visit(_ m: Markup, _ ctx: Ctx) {
        switch m {
        case let h as Heading:
            guard let r = range(h) else { break }
            var c = ctx
            c.size = theme.size * theme.headingScale[min(max(h.level, 1), 6) - 1]
            c.bold = true
            c.tinted = true
            let ps = NSMutableParagraphStyle()
            ps.paragraphSpacingBefore = theme.size * 0.4
            add(r, [.font: font(c), .paragraphStyle: ps, .foregroundColor: theme.heading])
            let lines = lineRanges(in: r)
            if lines.count > 1, let under = lines.last, match("^[ \\t]*(=+|-+)[ \\t]*$", in: under) != nil {
                addSpan(reveal: r, markers: [under]) // heading with a line of = or - under it
            } else if let first = range(h.child(at: 0)) {
                addSpan(reveal: r, markers: [NSRange(location: r.location, length: first.location - r.location)])
            }
            doc.headings.append(HeadingInfo(level: h.level, title: h.plainText, location: r.location))
            inlines(h, c)

        case let p as Paragraph:
            let only = p.childCount == 1 ? p.child(at: 0) : nil
            let linked = (only as? Markdown.Link).flatMap { $0.childCount == 1 ? $0.child(at: 0) as? Image : nil }
            if let img = only as? Image ?? linked, let r = range(p) {
                doc.blocks.append(Block(range: r, kind: .image(source: img.source ?? "", alt: img.plainText), key: "image:" + (img.source ?? "")))
            } else if let r = range(p), let m = match("^\\s*\\$\\$([\\s\\S]+?)\\$\\$\\s*$", in: r) {
                // A paragraph that is one $$...$$ formula.
                add(r, [.font: theme.font(size: ctx.size, mono: true), .foregroundColor: theme.marker])
                doc.blocks.append(Block(range: r, kind: .math(string(m.range(at: 1))), key: "math:" + string(m.range(at: 1))))
            } else {
                let before = doc.spans.count
                inlines(p, ctx)
                guard let r = range(p) else { break }
                // Inline formulas: $...$. Not in inline code. Same pattern as in `Export`.
                let codes = p.children.compactMap { $0 is InlineCode ? range($0) : nil }
                var at = r
                while let m = match(MarkdownStyler.inlineMath, in: at) {
                    at = NSRange(location: NSMaxRange(m.range), length: NSMaxRange(r) - NSMaxRange(m.range))
                    if codes.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) { continue }
                    // Markdown marks inside a formula are not marks.
                    doc.spans = doc.spans[..<before] + doc.spans[before...].filter { NSUnionRange($0.reveal, m.range) != m.range }
                    add(m.range, [.font: theme.font(size: ctx.size, mono: true), .foregroundColor: theme.marker])
                    doc.spans.append(Span(reveal: m.range, markers: [m.range], math: string(m.range(at: 1))))
                }
            }

        case let q as BlockQuote:
            guard let r = range(q) else { break }
            let lines = lineRanges(in: r)
            var markers = lines.compactMap { match("^[ \\t]*(>[ \\t]?)+", in: $0)?.range }
            var color = UIColor.separator
            if let first = lines.first, let a = match("^[ \\t]*>[ \\t]*(\\[!)(NOTE|TIP|IMPORTANT|WARNING|CAUTION)(\\])", in: first) {
                let colors: [String: UIColor] = ["NOTE": .systemBlue, "TIP": .systemGreen, "IMPORTANT": .systemPurple, "WARNING": .systemOrange, "CAUTION": .systemRed]
                color = colors[string(a.range(at: 2)).uppercased()] ?? color
                markers += [a.range(at: 1), a.range(at: 3)]
            }
            let ps = NSMutableParagraphStyle()
            ps.firstLineHeadIndent = 14; ps.headIndent = 14; ps.lineSpacing = theme.lineGap
            add(r, [.mdDecoration: Decoration.quote(color), .paragraphStyle: ps, .foregroundColor: theme.quote])
            addSpan(reveal: r, markers: markers)
            var c = ctx; c.tinted = true
            for child in q.children { visit(child, c) }
            if color != .separator, let first = lines.first, let a = match("(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\\]", in: first) {
                add(a.range(at: 1), [.foregroundColor: color, .font: theme.font(size: ctx.size, bold: true)])
            }

        case let code as CodeBlock:
            guard let r = range(code) else { break }
            if code.language?.lowercased() == "mermaid" {
                doc.blocks.append(Block(range: r, kind: .mermaid(code.code), key: "mermaid:" + code.code))
                break
            }
            if code.language?.lowercased() == "math" {
                add(r, [.font: theme.font(size: ctx.size, mono: true), .foregroundColor: theme.marker])
                doc.blocks.append(Block(range: r, kind: .math(code.code), key: "math:" + code.code))
                break
            }
            // Reading: an overlay view that scrolls sideways. Cursor inside: raw text with the same colors.
            add(r, [.font: theme.font(size: ctx.size, mono: true), .mdDecoration: Decoration.code, .foregroundColor: theme.codeText])
            let lines = lineRanges(in: r)
            var body = r
            if let first = lines.first, lines.count > 1, match("^[ \\t]*(```|~~~)", in: first) != nil {
                var fences = [first]
                if let last = lines.last, match("^[ \\t]*(```|~~~)[ \\t]*$", in: last) != nil { fences.append(last) }
                for f in fences { add(f, [.foregroundColor: theme.marker]) }
                let end = fences.count > 1 ? fences[1].location : NSMaxRange(r)
                body = NSRange(location: NSMaxRange(first), length: max(0, end - NSMaxRange(first)))
            }
            for t in Highlighter.tokens(string(body), language: code.language) {
                add(NSRange(location: body.location + t.range.location, length: t.range.length), [.foregroundColor: t.color])
            }
            if theme.livePreview {
                doc.blocks.append(Block(range: r, kind: .code(text: code.code, language: code.language), key: "code:\(code.language ?? ""):" + code.code))
            }

        case is ThematicBreak:
            guard let r = range(m) else { break }
            let ps = NSMutableParagraphStyle()
            ps.minimumLineHeight = theme.font().lineHeight
            add(r, [.mdDecoration: Decoration.rule, .paragraphStyle: ps])
            addSpan(reveal: r, markers: [r])

        case let item as ListItem:
            guard let r = range(item) else { break }
            if let found = match("^(?:([-*+])|\\d{1,9}[.)])(?:[ \\t]+|$)(?:(\\[[ x]\\])[ \\t]+)?", in: r) {
                let mk = found.range, dot = found.range(at: 1), box = found.range(at: 2)
                var lineStart = r.location
                while lineStart > 0, u[lineStart - 1] != 10, u[lineStart - 1] != 13 { lineStart -= 1 }
                // The part of the marker that stays visible. It sets the indent of wrapped lines.
                var shown = mk
                // The circle of a todo item is larger than the text: more room after the box, and a gap below the line so two circles do not touch.
                let todo = theme.livePreview && box.location != NSNotFound, todoGap = 9 + theme.size * 0.25
                add(mk, [.foregroundColor: theme.quote])
                if todo {
                    // Todo: hide "- ", draw a box on top of "[ ]".
                    add(NSRange(location: r.location, length: box.location - r.location), Theme.hidden)
                    add(box, [.foregroundColor: UIColor.clear, .mdBullet: u[box.location + 1] == 32 ? "todo" : "done"])
                    add(NSRange(location: NSMaxRange(box) - 1, length: 1), [.kern: todoGap])
                    // "x" is wider than " ". Without this the text of a ticked item starts more to the right.
                    if u[box.location + 1] != 32 { add(NSRange(location: box.location + 1, length: 1), [.kern: todoKern]) }
                    shown = NSRange(location: box.location, length: NSMaxRange(mk) - box.location)
                } else if theme.livePreview, dot.location != NSNotFound {
                    add(dot, [.foregroundColor: UIColor.clear, .mdBullet: "dot"])
                }
                let prefix = string(NSRange(location: lineStart, length: r.location - lineStart)) + string(shown)
                let indent = indentCache[prefix] ?? (prefix as NSString).size(withAttributes: [.font: theme.font()]).width
                indentCache[prefix] = indent
                let ps = NSMutableParagraphStyle()
                ps.headIndent = indent + (shown.location == mk.location ? 0 : todo ? todoGap : 9); ps.lineSpacing = theme.lineGap
                if todo { ps.paragraphSpacing = theme.size * 0.3 }
                add(r, [.paragraphStyle: ps])
            }
            for child in item.children { visit(child, ctx) }

        case let table as Markdown.Table:
            guard let r = range(table) else { break }
            // The cells come from the source text, not from the parser. Then an edit writes back exactly what the user typed.
            guard let data = TableModel(markdown: string(r)) else { break }
            add(r, [.font: theme.font(size: ctx.size, mono: true)]) // raw table: columns line up
            doc.blocks.append(Block(range: r, kind: .table(data), key: "table:" + string(r)))

        case is HTMLBlock:
            guard let r = range(m) else { break }
            add(r, [.font: theme.font(size: ctx.size, mono: true), .foregroundColor: theme.quote])
            // HTML with only a picture in it, for example <p align="center"><img src="a.png"></p>.
            if let img = match("<img\\s[^>]*?src\\s*=\\s*[\"']([^\"']+)[\"']", in: r),
               string(r).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let src = string(img.range(at: 1))
                doc.blocks.append(Block(range: r, kind: .image(source: src, alt: ""), key: "image:" + src))
            }

        case is Strong:
            var c = ctx; c.bold = true
            wrap(m, c, ctx.tinted ? [.font: font(c)] : [.font: font(c), .foregroundColor: theme.bold])
        case is Emphasis:
            var c = ctx; c.italic = true
            wrap(m, c, [.font: font(c)])
        case is Strikethrough:
            wrap(m, ctx, [.strikethroughStyle: NSUnderlineStyle.single.rawValue])
        case let link as Markdown.Link:
            var c = ctx; c.tinted = true
            wrap(m, c, [.foregroundColor: theme.link, .mdLink: link.destination ?? ""])
        case is InlineCode:
            guard let r = range(m) else { break }
            var c = ctx; c.mono = true
            add(r, ctx.tinted ? [.font: font(c), .backgroundColor: Look.codeFill] : [.font: font(c), .backgroundColor: Look.codeFill, .foregroundColor: theme.codeText])
            var n = 0
            while n < r.length / 2, u[r.location + n] == 96 { n += 1 }
            addSpan(reveal: r, markers: [NSRange(location: r.location, length: n), NSRange(location: NSMaxRange(r) - n, length: n)])
        case let img as Image:
            guard let r = range(m) else { break }
            add(r, [.foregroundColor: theme.quote])
            doc.blocks.append(Block(range: r, kind: .image(source: img.source ?? "", alt: img.plainText), key: "image:" + (img.source ?? ""), inline: true))

        default:
            for child in m.children { visit(child, ctx) }
        }
    }

    /// Styles a node with children. The markers are the parts of the node outside its children.
    private func wrap(_ m: Markup, _ ctx: Ctx, _ attrs: [NSAttributedString.Key: Any]) {
        if let r = range(m) {
            add(r, attrs)
            if let f = range(m.child(at: 0)), let l = range(m.child(at: m.childCount - 1)),
               f.location >= r.location, NSMaxRange(l) <= NSMaxRange(r) {
                addSpan(reveal: r, markers: [
                    NSRange(location: r.location, length: f.location - r.location),
                    NSRange(location: NSMaxRange(l), length: NSMaxRange(r) - NSMaxRange(l))])
            }
        }
        inlines(m, ctx)
    }

    /// Visits inline children. Handles <sub> and <sup> pairs, which arrive as separate HTML nodes.
    private func inlines(_ parent: Markup, _ ctx: Ctx) {
        var open: (tag: String, range: NSRange)?
        for child in parent.children {
            guard let html = child as? InlineHTML, let r = range(child) else { visit(child, ctx); continue }
            let tag = html.rawHTML.lowercased()
            if tag == "<sub>" || tag == "<sup>" {
                open = (tag, r)
            } else if let o = open, tag == "</" + o.tag.dropFirst() {
                let inner = NSRange(location: NSMaxRange(o.range), length: r.location - NSMaxRange(o.range))
                add(inner, [.font: theme.font(size: ctx.size * 0.72, bold: ctx.bold, italic: ctx.italic),
                            .baselineOffset: ctx.size * (o.tag == "<sub>" ? -0.2 : 0.35)])
                addSpan(reveal: NSUnionRange(o.range, r), markers: [o.range, r])
                open = nil
            } else {
                add(r, [.foregroundColor: theme.marker])
            }
        }
    }
}
