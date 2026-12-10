import Foundation

/// One text change: replace `range` with `text`, then put the cursor at `selection`.
struct Edit: Equatable { var range: NSRange; var text: String; var selection: NSRange }

enum Command {
    case bold, italic, strike, code, link, photo, heading, bullet, numbered, todo, quote, codeBlock, rule, table, date, indent, outdent, lineUp, lineDown
    case rowAbove, rowBelow, colLeft, colRight, deleteRow, deleteCol, rowUp, rowDown, colMoveLeft, colMoveRight
    case alignLeft, alignCenter, alignRight, cellUp, cellDown, cellLeft, cellRight, cellBreak
    /// Not text edits: the find bar, the sidebar, the command palette and the switches of Settings. `Shortcut.app` lists them.
    case find, findReplace, sidebar, palette, recent, livePreview, tableEditor, readOnly, linkedTodos
}

/// Pure text functions for the keyboard buttons and the Enter key. No UI.
/// ponytail: lines are split at "\n". Notes with Windows line ends (CRLF) can get mixed line ends from these commands.
enum EditorCommands {
    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let listRE = re("^([ \\t]*)(?:([-*+])|(\\d{1,9})([.)]))([ \\t]+)(\\[[ xX]\\][ \\t]+)?")
    private static let quoteRE = re("^[ \\t]*(?:>[ \\t]?)+")
    private static let ruleRE = re("^-{3,}[ \\t]*$")
    private static let prefixRE = re("^([ \\t]*)((?:[-*+]|\\d{1,9}[.)])[ \\t]+(?:\\[[ xX]\\][ \\t]+)?|#{1,6}[ \\t]+|>[ \\t]?)?")
    private static let delimiterRE = re("^[ \\t]*\\|?[ \\t]*:?-+:?[ \\t]*(\\|[ \\t]*:?-+:?[ \\t]*)*\\|?[ \\t]*$")

    private static func first(_ re: NSRegularExpression, _ s: String) -> NSTextCheckingResult? {
        re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length))
    }
    private static func len(_ s: String) -> Int { (s as NSString).length }
    private static func cursor(_ at: Int) -> NSRange { NSRange(location: at, length: 0) }

    /// The lines that `r` touches, without the last line end.
    static func lines(_ text: NSString, _ r: NSRange) -> NSRange {
        var start = 0, end = 0, contentsEnd = 0
        text.getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: r)
        return NSRange(location: start, length: contentsEnd - start)
    }

    // MARK: - Todo boxes

    /// Ticks or unticks the box at `box` (the range of "[ ]" or "[x]").
    /// With `linked`, the boxes nested below get the same state, and each box above is ticked only when all boxes below it are ticked.
    /// ponytail: reads all lines of the note on each tap. Limit the scan to the list around the box if a tap gets slow on a very large note.
    /// With `sink`, the ticked items then go below the open items of their list (`sunk`).
    static func toggleTodo(in text: NSString, box: NSRange, linked: Bool, sink: Bool = false, selection: NSRange) -> Edit {
        let edit = tick(in: text, box: box, linked: linked, selection: selection)
        guard sink else { return edit }
        // A tick changes no length, so a place in `text` is the same place in `new`.
        let new = text.replacingCharacters(in: edit.range, with: edit.text)
        let old = new.components(separatedBy: "\n")
        let line = text.substring(to: box.location).components(separatedBy: "\n").count - 1
        let order = sunk(old, line: line)
        let out = order.map { old[$0] }.joined(separator: "\n") as NSString
        var lo = 0, hi = text.length
        while lo < hi, text.character(at: lo) == out.character(at: lo) { lo += 1 }
        while hi > lo, text.character(at: hi - 1) == out.character(at: hi - 1) { hi -= 1 }
        // The cursor stays in its line when the line moves.
        let at = text.substring(to: selection.location).components(separatedBy: "\n")
        let start = order.prefix { $0 != at.count - 1 }.reduce(0) { $0 + len(old[$1]) + 1 } + len(at.last!)
        let r = NSRange(location: lo, length: hi - lo)
        return Edit(range: r, text: out.substring(with: r), selection: NSRange(location: start, length: start == selection.location ? selection.length : 0))
    }

    /// The new order of `lines` (old line numbers): in the list of the item on line `line`, and in the list of each item above it,
    /// the ticked items are below the open items. The order inside the two groups stays. Lines nested below an item move with it.
    /// ponytail: an empty line ends a list. A numbered item keeps its number.
    static func sunk(_ lines: [String], line: Int) -> [Int] {
        var order = Array(lines.indices)
        let rows = lines.map { s -> (indent: Int, item: Bool, done: Bool, blank: Bool) in
            let m = first(listRE, s), lead = s.prefix { $0 == " " || $0 == "\t" }
            let box = m?.range(at: 6) ?? NSRange(location: NSNotFound, length: 0)
            return (lead.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }, m != nil, box.location != NSNotFound && (s as NSString).character(at: box.location + 1) != 32, lead.count == s.count)
        }
        guard rows.indices.contains(line) else { return order }
        var cur = line // a place in `order`. Only lines at and below `lo` move, and the next `cur` is above `lo`.
        while true {
            let d = rows[order[cur]].indent
            func member(_ i: Int) -> Bool { let r = rows[order[i]]; return !r.blank && (r.indent > d || (r.indent == d && r.item)) }
            var lo = cur, hi = cur + 1
            while lo > 0, member(lo - 1) { lo -= 1 }
            while hi < order.count, member(hi) { hi += 1 }
            var blocks: [[Int]] = []
            for i in order[lo..<hi] {
                if rows[i].indent == d || blocks.isEmpty { blocks.append([]) }
                blocks[blocks.count - 1].append(i)
            }
            order.replaceSubrange(lo..<hi, with: (blocks.filter { !rows[$0[0]].done } + blocks.filter { rows[$0[0]].done }).flatMap { $0 })
            guard let p = (0..<lo).last(where: { !rows[order[$0]].blank && rows[order[$0]].indent < d }), rows[order[p]].item else { return order }
            cur = p
        }
    }

    private static func tick(in text: NSString, box: NSRange, linked: Bool, selection: NSRange) -> Edit {
        let on = text.character(at: box.location + 1) == 32
        var set = [box.location + 1: on]
        if linked {
            // One row per line: indent width, place of the tick character (nil = no box), is it a list item, is it blank.
            var rows: [(indent: Int, mark: Int?, item: Bool, blank: Bool)] = [], me = 0
            text.enumerateSubstrings(in: NSRange(location: 0, length: text.length), options: .byLines) { s, r, _, _ in
                let s = s ?? "", m = first(listRE, s)
                let lead = s.prefix { $0 == " " || $0 == "\t" }
                let mark = m.flatMap { $0.range(at: 6).location == NSNotFound ? nil : r.location + $0.range(at: 6).location + 1 }
                if mark == box.location + 1 { me = rows.count }
                rows.append((lead.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }, mark, m != nil, lead.count == s.count))
            }
            func ticked(_ at: Int) -> Bool { set[at] ?? (text.character(at: at) != 32) }
            func below(_ i: Int) -> [Int] {
                var out: [Int] = [], j = i + 1
                while j < rows.count, rows[j].blank || rows[j].indent > rows[i].indent { if let m = rows[j].mark { out.append(m) }; j += 1 }
                return out
            }
            if !rows.isEmpty {
                for m in below(me) { set[m] = on }
                var cur = me
                while let p = (0..<cur).last(where: { !rows[$0].blank && rows[$0].indent < rows[cur].indent }), rows[p].item {
                    if let m = rows[p].mark { set[m] = below(p).allSatisfy(ticked) }
                    cur = p
                }
            }
        }
        let lo = set.keys.min()!, hi = set.keys.max()!
        let out = NSMutableString(string: text.substring(with: NSRange(location: lo, length: hi - lo + 1)))
        for (at, v) in set { out.replaceCharacters(in: NSRange(location: at - lo, length: 1), with: v ? "x" : " ") }
        return Edit(range: NSRange(location: lo, length: hi - lo + 1), text: out as String, selection: selection)
    }

    // MARK: - Enter key

    /// True when the first line of the selection is a list item. Tab and Shift-Tab then move the item in and out.
    static func inList(_ text: NSString, _ sel: NSRange) -> Bool {
        first(listRE, text.substring(with: lines(text, cursor(sel.location)))) != nil
    }

    /// What Enter does in a list, quote or table. Nil = a normal new line.
    static func newline(in text: NSString, at sel: NSRange) -> Edit? {
        if tableRange(in: text, at: sel.location) != nil { return tableEdit(.cellDown, text, sel, enter: true) }
        let line = lines(text, cursor(sel.location))
        let s = text.substring(with: line), ns = s as NSString
        let col = sel.location - line.location
        var next: String?, markerLength = 0, number: Int?, indent = "", delimiter = ""
        if let m = first(listRE, s) {
            func g(_ i: Int) -> String { m.range(at: i).location == NSNotFound ? "" : ns.substring(with: m.range(at: i)) }
            // ponytail: the numbers of the items below do not change. Markdown shows them in order anyway.
            let marker = g(2).isEmpty ? "\((Int(g(3)) ?? 0) + 1)" + g(4) : g(2)
            next = g(1) + marker + g(5) + (g(6).isEmpty ? "" : "[ ] ")
            markerLength = m.range.length
            (number, indent, delimiter) = (Int(g(3)), g(1), g(4))
        } else if let m = first(quoteRE, s) {
            next = ns.substring(with: m.range)
            markerLength = m.range.length
        }
        if let next, col >= markerLength {
            // Enter on an empty item ends the list. A nested empty item goes one level out first.
            if ns.length == markerLength {
                guard !indent.isEmpty else { return Edit(range: line, text: "", selection: cursor(line.location)) }
                let out = String(s.dropFirst(s.hasPrefix("\t") ? 1 : min(4, indent.prefix { $0 == " " }.count)))
                return Edit(range: line, text: out, selection: cursor(line.location + len(out)))
            }
            var edit = Edit(range: sel, text: "\n" + next, selection: cursor(sel.location + 1 + len(next)))
            // The numbered items below go up by one. Only when they counted up by one before.
            // ponytail: stops at an empty line, and a deleted item does not renumber. Markdown shows the numbers in order anyway.
            if let number {
                var at = NSMaxRange(line), expect = number + 1, out = text.substring(with: NSRange(location: NSMaxRange(sel), length: max(0, NSMaxRange(line) - NSMaxRange(sel))))
                while at < text.length {
                    let l = lines(text, cursor(at + 1)), t = text.substring(with: l), nt = t as NSString
                    if let m = first(listRE, t), nt.substring(with: m.range(at: 1)) == indent, m.range(at: 3).location != NSNotFound {
                        guard nt.substring(with: m.range(at: 4)) == delimiter, Int(nt.substring(with: m.range(at: 3))) == expect else { break }
                        expect += 1
                        out += "\n" + indent + "\(expect)" + nt.substring(from: NSMaxRange(m.range(at: 3)))
                        edit.range.length = NSMaxRange(l) - sel.location
                        edit.text = "\n" + next + out
                    } else if t.hasPrefix(indent + " ") || t.hasPrefix(indent + "\t") {
                        out += "\n" + t // a deeper line of the item above
                    } else { break }
                    at = NSMaxRange(l)
                }
            }
            return edit
        }
        // "---" directly under text makes a heading in markdown. The user wants a separator: add an empty line above it.
        if first(ruleRE, s) != nil, sel.length == 0, col == ns.length, line.location > 0 {
            let above = text.substring(with: lines(text, cursor(line.location - 1))).trimmingCharacters(in: .whitespaces)
            let head = text.substring(to: line.location)
            let frontMatter = head.hasPrefix("---\n") && !head.contains("\n\n")
            if !above.isEmpty, !frontMatter {
                let t = "\n" + s + "\n"
                return Edit(range: line, text: t, selection: cursor(line.location + len(t)))
            }
        }
        return nil
    }

    // MARK: - Pictures

    /// The folder for a new picture, relative to the folder of the note. "" = next to the note.
    /// `mode`: 0 = next to the note, 1 = "assets", 2 = "<note name>.assets", 3 = `custom`.
    /// A custom name that leaves the note's folder ("..", a full path) is not used.
    static func pictureFolder(mode: Int, custom: String, note: String) -> String {
        switch mode {
        case 1: return "assets"
        case 2: return note + ".assets"
        case 3:
            let parts = custom.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && $0 != "." }
            return parts.contains("..") ? "" : parts.joined(separator: "/")
        default: return ""
        }
    }

    /// Writes the picture link at the cursor. `path` is relative to the note.
    static func picture(_ path: String, in text: NSString, selection sel: NSRange) -> Edit {
        let link = "![](" + (path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path) + ")"
        let line = lines(text, sel)
        // Alone on its line the picture shows as a block. In a line with text, give it its own paragraph.
        let lead = line.length == 0 ? "" : "\n\n"
        let at = line.length == 0 ? sel.location : NSMaxRange(line)
        return Edit(range: cursor(at), text: lead + link + "\n", selection: cursor(at + len(lead + link) + 1))
    }

    // MARK: - Buttons

    static func edit(_ c: Command, in text: NSString, selection sel: NSRange, today: Date = Date()) -> Edit? {
        let block = lines(text, sel)
        let lineEnd = NSMaxRange(block)
        func insertBlock(_ t: String, cursorAt: Int) -> Edit {
            let lead = block.length == 0 ? "" : "\n\n"
            return Edit(range: cursor(lineEnd), text: lead + t, selection: cursor(lineEnd + len(lead) + cursorAt))
        }
        switch c {
        case .bold: return wrap("**", text, sel)
        case .italic: return wrap("_", text, sel)
        case .strike: return wrap("~~", text, sel)
        case .code: return wrap("`", text, sel)
        case .link:
            return Edit(range: sel, text: "[" + text.substring(with: sel) + "](url)", selection: NSRange(location: NSMaxRange(sel) + 3, length: 3))
        case .heading, .bullet, .numbered, .todo, .quote: return prefix(c, text, sel, block)
        case .codeBlock:
            return Edit(range: block, text: "```\n" + text.substring(with: block) + "\n```", selection: cursor(block.location + 3))
        case .rule: return insertBlock("---\n", cursorAt: 4)
        case .photo: return nil // needs the photo picker; see `picture` below
        // A table row is one line of text in markdown. "<br>" is the line break that GitHub shows inside a cell.
        case .cellBreak: return Edit(range: sel, text: "<br>", selection: cursor(sel.location + 4))
        case .table:
            let head = "| Column 1 | Column 2 |\n| --- | --- |\n| "
            return insertBlock(head + " |  |\n", cursorAt: len(head))
        case .date:
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd"
            let d = f.string(from: today)
            return Edit(range: sel, text: d, selection: cursor(sel.location + len(d)))
        case .indent, .outdent:
            var firstDelta = 0
            let out = text.substring(with: block).components(separatedBy: "\n").enumerated().map { i, l -> String in
                var new = "    " + l
                if c == .outdent {
                    let n = l.hasPrefix("\t") ? 1 : min(4, l.prefix { $0 == " " }.count)
                    new = String(l.dropFirst(n))
                }
                if i == 0 { firstDelta = len(new) - len(l) }
                return new
            }.joined(separator: "\n")
            let start = max(block.location, sel.location + firstDelta)
            let end = max(start, NSMaxRange(sel) + len(out) - block.length)
            return renumber(Edit(range: block, text: out, selection: NSRange(location: start, length: end - start)), in: text)
        case .lineUp:
            guard block.location > 0 else { return nil }
            let prev = lines(text, cursor(block.location - 1))
            return Edit(range: NSUnionRange(prev, block), text: text.substring(with: block) + "\n" + text.substring(with: prev),
                        selection: NSRange(location: sel.location - prev.length - 1, length: sel.length))
        case .lineDown:
            guard lineEnd < text.length else { return nil }
            let next = lines(text, cursor(lineEnd + 1))
            guard next.location > block.location else { return nil }
            return Edit(range: NSUnionRange(block, next), text: text.substring(with: next) + "\n" + text.substring(with: block),
                        selection: NSRange(location: sel.location + next.length + 1, length: sel.length))
        default: return tableEdit(c, text, sel)
        }
    }

    /// Puts the marker around the selection. Removes it when it is there already.
    /// After an indent or an outdent (`e` = the moved lines): a moved numbered item gets the next number of its new list, or 1 when it starts a list.
    /// The numbered items below count on from there. The items above do not change.
    // ponytail: looks only at the lines around the moved lines up to the next empty line. Markdown shows the numbers in order anyway.
    private static func renumber(_ e: Edit, in text: NSString) -> Edit {
        func blank(_ r: NSRange) -> Bool { text.substring(with: r).trimmingCharacters(in: .whitespaces).isEmpty }
        var lo = e.range.location, hi = NSMaxRange(e.range)
        while lo > 0 { let l = lines(text, cursor(lo - 1)); if blank(l) { break }; lo = l.location }
        while hi < text.length { let l = lines(text, cursor(hi + 1)); if blank(l) { break }; hi = NSMaxRange(l) }
        let above = text.substring(with: NSRange(location: lo, length: e.range.location - lo)).components(separatedBy: "\n").dropLast()
        let below = text.substring(with: NSRange(location: NSMaxRange(e.range), length: hi - NSMaxRange(e.range))).components(separatedBy: "\n").dropFirst()
        let moved = e.text.components(separatedBy: "\n")
        let all = above + moved + below
        // One entry for each list level that is open: indent width, the number of its last item (nil = bullet), and the number that item had before.
        var stack: [(w: Int, n: Int?, was: Int?)] = []
        var out: [String] = [], pos = lo, sel = (e.selection.location, NSMaxRange(e.selection)), dirty = false
        for (i, l) in all.enumerated() {
            let ns = l as NSString, isMoved = i >= above.count && i < above.count + moved.count
            dirty = dirty || isMoved
            let w = l.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            var new = l
            if let m = first(listRE, l) {
                while let top = stack.last, top.w > w { stack.removeLast() }
                let top = stack.last?.w == w ? stack.removeLast() : nil
                if m.range(at: 3).location == NSNotFound { stack.append((w, nil, nil)) } else {
                    let own = Int(ns.substring(with: m.range(at: 3))) ?? 1
                    var n = own
                    if let last = top?.n {
                        // A list that has the same number on each item ("1. 1. 1.") stays like that.
                        if isMoved || (dirty && own != top?.was) { n = last + 1 }
                    } else if dirty { n = 1 }
                    stack.append((w, n, isMoved ? top?.was : own))
                    if n != own {
                        new = ns.replacingCharacters(in: m.range(at: 3), with: "\(n)")
                        let d = len(new) - ns.length, at = pos + m.range(at: 3).location
                        if at < e.selection.location { sel.0 += d }
                        if at < NSMaxRange(e.selection) { sel.1 += d }
                    }
                }
            } else if !l.trimmingCharacters(in: .whitespaces).isEmpty {
                while let top = stack.last, top.w >= w { stack.removeLast() } // deeper text belongs to the item above
            }
            out.append(new)
            pos += ns.length + 1
        }
        guard out != Array(all) else { return e }
        return Edit(range: NSRange(location: lo, length: hi - lo), text: out.joined(separator: "\n"), selection: NSRange(location: sel.0, length: sel.1 - sel.0))
    }

    private static func wrap(_ m: String, _ text: NSString, _ sel: NSRange) -> Edit {
        // Spaces at the two ends of the selection stay outside the marks: `** a **` is not bold in markdown.
        var sel = sel
        let space = CharacterSet.whitespacesAndNewlines
        while sel.length > 0, let c = UnicodeScalar(text.character(at: sel.location)), space.contains(c) { sel.location += 1; sel.length -= 1 }
        while sel.length > 0, let c = UnicodeScalar(text.character(at: NSMaxRange(sel) - 1)), space.contains(c) { sel.length -= 1 }
        let n = len(m)
        let before = NSRange(location: sel.location - n, length: n), after = NSRange(location: NSMaxRange(sel), length: n)
        if before.location >= 0, NSMaxRange(after) <= text.length, text.substring(with: before) == m, text.substring(with: after) == m {
            return Edit(range: NSRange(location: before.location, length: sel.length + 2 * n), text: text.substring(with: sel),
                        selection: NSRange(location: before.location, length: sel.length))
        }
        // The selection is inside an element of this kind on its line: take the marks of that element away (no bold inside bold).
        for hit in spans[m]?.matches(in: text as String, range: lines(text, sel)) ?? [] where hit.range.location <= sel.location && NSMaxRange(sel) <= NSMaxRange(hit.range) {
            let inner = hit.range(at: 1).location != NSNotFound ? hit.range(at: 1) : hit.range(at: 2)
            func at(_ i: Int) -> Int { min(max(i - (inner.location - hit.range.location), hit.range.location), hit.range.location + inner.length) }
            return Edit(range: hit.range, text: text.substring(with: inner), selection: NSRange(location: at(sel.location), length: at(NSMaxRange(sel)) - at(sel.location)))
        }
        return Edit(range: sel, text: m + text.substring(with: sel) + m, selection: NSRange(location: sel.location + n, length: sel.length))
    }

    /// The inline elements that `wrap` can take away, by the mark that the app writes. Group 1 or 2 is the text inside.
    /// ponytail: a pattern on one line, not the markdown parser. It also finds marks inside inline code.
    private static let spans = [
        "**": re("\\*\\*(.+?)\\*\\*|__(.+?)__"),
        "_": re("(?<!\\*)\\*(?![*\\s])(.+?)(?<![*\\s])\\*(?!\\*)|(?<![\\w_])_(?![_\\s])(.+?)(?<![_\\s])_(?![\\w_])"),
        "~~": re("~~(.+?)~~"),
        "`": re("`(.+?)`"),
    ]

    /// Sets or removes a line marker (heading, list, todo, quote) on each selected line.
    private static func prefix(_ c: Command, _ text: NSString, _ sel: NSRange, _ block: NSRange) -> Edit {
        func kind(_ m: String) -> String {
            if m.isEmpty { return "" }
            if m.hasPrefix("#") { return "h\(m.prefix { $0 == "#" }.count)" }
            if m.hasPrefix(">") { return "quote" }
            if m.contains("[") { return "todo" }
            return m.first!.isNumber ? "numbered" : "bullet"
        }
        var firstDelta = 0
        let out = text.substring(with: block).components(separatedBy: "\n").enumerated().map { i, l -> String in
            let ns = l as NSString, m = first(prefixRE, l)!
            let indent = ns.substring(with: m.range(at: 1))
            let old = m.range(at: 2).location == NSNotFound ? "" : ns.substring(with: m.range(at: 2))
            let rest = ns.substring(from: m.range.length)
            var new: String
            switch c {
            case .heading: new = ["h1": "## ", "h2": "### ", "h3": ""][kind(old)] ?? "# "
            case .bullet: new = "- "
            case .numbered: new = "\(i + 1). "
            case .todo: new = "- [ ] "
            default: new = "> "
            }
            if c != .heading, kind(old) == kind(new) { new = "" }
            if i == 0 { firstDelta = len(new) - len(old) }
            return indent + new + rest
        }.joined(separator: "\n")
        let start = max(block.location, sel.location + firstDelta)
        let end = max(start, NSMaxRange(sel) + len(out) - block.length)
        return Edit(range: block, text: out, selection: NSRange(location: start, length: end - start))
    }

    // MARK: - Tables (work on the raw table text)

    /// The table around `loc`: lines with "|" and a delimiter row as the second line.
    static func tableRange(in text: NSString, at loc: Int) -> NSRange? {
        func isRow(_ r: NSRange) -> Bool { text.substring(with: r).contains("|") }
        let here = lines(text, cursor(min(loc, text.length)))
        guard isRow(here) else { return nil }
        var rows = [here]
        while rows[0].location > 0 {
            let p = lines(text, cursor(rows[0].location - 1))
            guard isRow(p) else { break }
            rows.insert(p, at: 0)
        }
        while NSMaxRange(rows[rows.count - 1]) < text.length {
            let n = lines(text, cursor(NSMaxRange(rows[rows.count - 1]) + 1))
            guard n.location > rows[rows.count - 1].location, isRow(n) else { break }
            rows.append(n)
        }
        guard let d = rows.firstIndex(where: { first(delimiterRE, text.substring(with: $0)) != nil }), d >= 1,
              here.location >= rows[d - 1].location else { return nil }
        return NSUnionRange(rows[d - 1], rows[rows.count - 1])
    }

    private static func tableEdit(_ c: Command, _ text: NSString, _ sel: NSRange, enter: Bool = false) -> Edit? {
        guard let range = tableRange(in: text, at: sel.location), var t = TableModel(markdown: text.substring(with: range)) else { return nil }
        // Where the cursor is.
        let before = text.substring(with: NSRange(location: range.location, length: sel.location - range.location)).components(separatedBy: "\n")
        var row = max(0, before.count - 2)
        let line = before[before.count - 1]
        let lead = line.trimmingCharacters(in: .whitespaces).hasPrefix("|") ? 1 : 0
        var col = min(max(TableModel.split(line).count - 1 - lead, 0), t.cols - 1)
        // Enter on an empty last row removes the row and leaves the table.
        if enter, row > 0, row == t.rows.count - 1, t.rows[row].allSatisfy(\.isEmpty) {
            t.rows.removeLast()
            let out = t.markdown().text
            return Edit(range: range, text: out + "\n", selection: cursor(range.location + len(out) + 1))
        }
        guard t.apply(c, row: &row, col: &col) else { return nil }
        let out = t.markdown()
        return Edit(range: range, text: out.text, selection: cursor(range.location + out.ends[row][col]))
    }

    /// Makes a selection smaller when it starts or ends with a hidden markdown mark (ticks, stars, "# ").
    /// `markers` are in document order. A mark that is the whole selection stays.
    static func trim(_ sel: NSRange, markers: [NSRange], in ns: NSString) -> NSRange {
        var lo = sel.location, hi = NSMaxRange(sel), end = hi
        while end > lo, [10, 13].contains(ns.character(at: end - 1)) { end -= 1 } // a triple tap can take the line end too
        for m in markers {
            if m.location == lo, NSMaxRange(m) < end { lo = NSMaxRange(m) }
            if NSMaxRange(m) == end, m.location > lo { end = m.location; hi = end }
        }
        return NSRange(location: lo, length: hi - lo)
    }

    /// Fuzzy match for the search of the sidebar. nil = no match. A lower number is a better match.
    /// The query as one piece wins (0 and up, by its place). If not: its letters in sequence with gaps (100 and up, by the gaps).
    static func fuzzy(_ query: String, in text: String) -> Int? {
        let fold = { (s: String) in Array(s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0 != " " }) }
        let q = fold(query), t = fold(text)
        guard !q.isEmpty, q.count <= t.count else { return nil }
        if let at = (0...(t.count - q.count)).first(where: { Array(t[$0..<($0 + q.count)]) == q }) { return at }
        var i = 0, first = -1, last = 0
        for (n, c) in t.enumerated() where i < q.count && c == q[i] {
            if first < 0 { first = n }
            last = n; i += 1
        }
        return i == q.count ? 100 + (last - first + 1 - q.count) : nil
    }
}

/// A table as rows of cells. Reads and writes the markdown text. Used by the raw table commands and by the table editor.
struct TableModel: Equatable {
    /// rows[0] is the header. Each cell is markdown text. A "|" in a cell has no backslash here.
    var rows: [[String]]
    /// One entry for each column: "" (not set), "l", "r" or "lr" (center).
    var align: [String]
    var cols: Int { align.count }
    /// The same table with no spaces around the cell text. Two tables with equal `trimmed` are the same markdown.
    var trimmed: TableModel { TableModel(rows: rows.map { $0.map { $0.trimmingCharacters(in: .whitespaces) } }, align: align) }

    init(rows: [[String]], align: [String]) { self.rows = rows; self.align = align }

    /// Nil when the text is not a table. Lines can start with a list indent or a quote mark.
    init?(markdown: String) {
        let src = markdown.components(separatedBy: "\n").map { $0.replacingOccurrences(of: "^[ \\t]*(>[ \\t]?)*", with: "", options: .regularExpression) }
        guard src.count >= 2 else { return nil }
        rows = [TableModel.cells(src[0])] + src.dropFirst(2).map(TableModel.cells)
        align = TableModel.cells(src[1]).map { ($0.hasPrefix(":") ? "l" : "") + ($0.hasSuffix(":") ? "r" : "") }
        let n = max(rows.map(\.count).max() ?? 1, 1)
        rows = rows.map { $0 + Array(repeating: "", count: n - $0.count) }
        align = Array((align + Array(repeating: "", count: n)).prefix(n))
    }

    /// Splits a row at each "|" that has no backslash before it.
    /// ponytail: a "|" inside inline code counts as a column border.
    static func split(_ line: String) -> [String] {
        var out: [String] = [], cur = "", escaped = false
        for ch in line {
            if ch == "|", !escaped { out.append(cur); cur = "" } else { cur.append(ch) }
            escaped = ch == "\\" && !escaped
        }
        return out + [cur]
    }

    private static func cells(_ line: String) -> [String] {
        var parts = split(line).map { $0.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\\|", with: "|") }
        if parts.first == "" { parts.removeFirst() }
        if parts.last == "" { parts.removeLast() }
        return parts
    }

    /// Runs a table command at the cell (row, col) and moves (row, col) to the cell to edit next. False = not possible.
    mutating func apply(_ c: Command, row: inout Int, col: inout Int) -> Bool {
        let last = rows.count - 1, blank = Array(repeating: "", count: cols)
        switch c {
        case .rowAbove: row = max(row, 1); rows.insert(blank, at: row)
        case .rowBelow: row += 1; rows.insert(blank, at: row)
        case .colLeft, .colRight:
            if c == .colRight { col += 1 }
            for i in rows.indices { rows[i].insert("", at: col) }
            align.insert("", at: col)
        case .deleteRow:
            guard row > 0 else { return false }
            rows.remove(at: row); row = min(row, rows.count - 1)
        case .deleteCol:
            guard cols > 1 else { return false }
            for i in rows.indices { rows[i].remove(at: col) }
            align.remove(at: col); col = min(col, cols - 1)
        case .rowUp:
            guard row > 1 else { return false }
            rows.swapAt(row, row - 1); row -= 1
        case .rowDown:
            guard row > 0, row < last else { return false }
            rows.swapAt(row, row + 1); row += 1
        case .colMoveLeft, .colMoveRight:
            let to = c == .colMoveLeft ? col - 1 : col + 1
            guard to >= 0, to < cols else { return false }
            for i in rows.indices { rows[i].swapAt(col, to) }
            align.swapAt(col, to); col = to
        case .alignLeft: align[col] = "l"
        case .alignCenter: align[col] = "lr"
        case .alignRight: align[col] = "r"
        case .cellUp:
            guard row > 0 else { return false }
            row -= 1
        case .cellDown:
            if row == last { rows.append(blank) }
            row += 1
        case .cellLeft:
            if col > 0 { col -= 1 } else if row > 0 { row -= 1; col = cols - 1 } else { return false }
        case .cellRight:
            if col < cols - 1 { col += 1 } else { if row == last { rows.append(blank) }; row += 1; col = 0 }
        default: return false
        }
        return true
    }

    /// Moves the rows (or columns) in `r` so that they start in front of the old index `to` (0...count). Gives their new place.
    mutating func move(_ r: ClosedRange<Int>, to: Int, rows isRows: Bool) -> ClosedRange<Int> {
        let start = to > r.upperBound ? to - r.count : min(to, r.lowerBound)
        func moved<T>(_ a: [T]) -> [T] {
            var rest = a
            rest.removeSubrange(r)
            rest.insert(contentsOf: a[r], at: start)
            return rest
        }
        if isRows { rows = moved(rows) } else { rows = rows.map(moved); align = moved(align) }
        return start...(start + r.count - 1)
    }

    /// Paste of clipboard text into a block of cells: a tab starts the next cell, a new line starts the next row.
    /// One value fills the whole block. More values start at the first cell of the block; the table grows when it is too small.
    mutating func paste(_ text: String, rows r: ClosedRange<Int>, cols c: ClosedRange<Int>) {
        var lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        while lines.count > 1, lines.last == "" { lines.removeLast() }
        let grid = lines.map { $0.components(separatedBy: "\t") }
        if grid.count == 1, grid[0].count == 1 {
            for row in r { for col in c { rows[row][col] = grid[0][0] } }
            return
        }
        let needCols = c.lowerBound + (grid.map(\.count).max() ?? 0)
        if needCols > cols {
            let more = Array(repeating: "", count: needCols - cols)
            rows = rows.map { $0 + more }
            align += more
        }
        while rows.count < r.lowerBound + grid.count { rows.append(Array(repeating: "", count: cols)) }
        for (i, line) in grid.enumerated() { for (j, value) in line.enumerated() { rows[r.lowerBound + i][c.lowerBound + j] = value } }
    }

    mutating func delete(_ r: ClosedRange<Int>, rows isRows: Bool) {
        if isRows { rows.removeSubrange(r) } else {
            for i in rows.indices { rows[i].removeSubrange(r) }
            align.removeSubrange(r)
        }
    }

    /// The table as markdown with even columns. `ends` = where each cell's text ends (UTF-16 offset in `text`).
    func markdown() -> (text: String, ends: [[Int]]) {
        let cells = rows.map { $0.map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "|", with: "\\|") } }
        let width = (0..<cols).map { c in max(3, cells.map { $0[c].count }.max() ?? 0) }
        var out = "", ends: [[Int]] = []
        for (r, row) in cells.enumerated() {
            var rowEnds: [Int] = []
            out += "|"
            for (i, cell) in row.enumerated() {
                out += " " + cell
                rowEnds.append((out as NSString).length)
                out += String(repeating: " ", count: width[i] - cell.count) + " |"
            }
            ends.append(rowEnds)
            if r == 0 {
                out += "\n|" + (0..<cols).map { i in
                    " " + (align[i].hasPrefix("l") ? ":" : "-") + String(repeating: "-", count: width[i] - 2) + (align[i].hasSuffix("r") ? ":" : "-") + " |"
                }.joined()
            }
            if r < cells.count - 1 { out += "\n" }
        }
        return (out, ends)
    }
}
