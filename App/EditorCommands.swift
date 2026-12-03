import Foundation

/// One text change: replace `range` with `text`, then put the cursor at `selection`.
struct Edit: Equatable { var range: NSRange; var text: String; var selection: NSRange }

enum Command {
    case bold, italic, strike, code, link, heading, bullet, numbered, todo, quote, codeBlock, rule, table, date, indent, outdent, lineUp, lineDown
    case rowAbove, rowBelow, colLeft, colRight, deleteRow, deleteCol, rowUp, rowDown, colMoveLeft, colMoveRight
    case alignLeft, alignCenter, alignRight, cellUp, cellDown, cellLeft, cellRight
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

    // MARK: - Enter key

    /// What Enter does in a list, quote or table. Nil = a normal new line.
    static func newline(in text: NSString, at sel: NSRange) -> Edit? {
        if tableRange(in: text, at: sel.location) != nil { return tableEdit(.cellDown, text, sel, enter: true) }
        let line = lines(text, cursor(sel.location))
        let s = text.substring(with: line), ns = s as NSString
        let col = sel.location - line.location
        var next: String?, markerLength = 0
        if let m = first(listRE, s) {
            func g(_ i: Int) -> String { m.range(at: i).location == NSNotFound ? "" : ns.substring(with: m.range(at: i)) }
            // ponytail: the numbers of the items below do not change. Markdown shows them in order anyway.
            let marker = g(2).isEmpty ? "\((Int(g(3)) ?? 0) + 1)" + g(4) : g(2)
            next = g(1) + marker + g(5) + (g(6).isEmpty ? "" : "[ ] ")
            markerLength = m.range.length
        } else if let m = first(quoteRE, s) {
            next = ns.substring(with: m.range)
            markerLength = m.range.length
        }
        if let next, col >= markerLength {
            // Enter on an empty item ends the list.
            if ns.length == markerLength { return Edit(range: line, text: "", selection: cursor(line.location)) }
            return Edit(range: sel, text: "\n" + next, selection: cursor(sel.location + 1 + len(next)))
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
            return Edit(range: block, text: out, selection: NSRange(location: start, length: end - start))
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
    private static func wrap(_ m: String, _ text: NSString, _ sel: NSRange) -> Edit {
        let n = len(m)
        let before = NSRange(location: sel.location - n, length: n), after = NSRange(location: NSMaxRange(sel), length: n)
        if before.location >= 0, NSMaxRange(after) <= text.length, text.substring(with: before) == m, text.substring(with: after) == m {
            return Edit(range: NSRange(location: before.location, length: sel.length + 2 * n), text: text.substring(with: sel),
                        selection: NSRange(location: before.location, length: sel.length))
        }
        return Edit(range: sel, text: m + text.substring(with: sel) + m, selection: NSRange(location: sel.location + n, length: sel.length))
    }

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

    /// Splits a row at each "|" that has no backslash before it.
    /// ponytail: a "|" inside inline code counts as a column border.
    private static func split(_ line: String) -> [String] {
        var out: [String] = [], cur = "", escaped = false
        for ch in line {
            if ch == "|", !escaped { out.append(cur); cur = "" } else { cur.append(ch) }
            escaped = ch == "\\" && !escaped
        }
        return out + [cur]
    }

    private static func cells(_ line: String) -> [String] {
        var parts = split(line).map { $0.trimmingCharacters(in: .whitespaces) }
        if parts.first == "" { parts.removeFirst() }
        if parts.last == "" { parts.removeLast() }
        return parts
    }

    private static func tableEdit(_ c: Command, _ text: NSString, _ sel: NSRange, enter: Bool = false) -> Edit? {
        guard let range = tableRange(in: text, at: sel.location) else { return nil }
        let src = text.substring(with: range).components(separatedBy: "\n")
        var rows = [cells(src[0])] + src.dropFirst(2).map(cells)
        var align = cells(src[1]).map { ($0.hasPrefix(":") ? "l" : "") + ($0.hasSuffix(":") ? "r" : "") }
        let cols = max(rows.map(\.count).max() ?? 1, 1)
        rows = rows.map { $0 + Array(repeating: "", count: cols - $0.count) }
        align = Array((align + Array(repeating: "", count: cols)).prefix(cols))

        // Where the cursor is.
        let before = text.substring(with: NSRange(location: range.location, length: sel.location - range.location)).components(separatedBy: "\n")
        var row = max(0, before.count - 2)
        let lead = before[before.count - 1].trimmingCharacters(in: .whitespaces).hasPrefix("|") ? 1 : 0
        var col = min(max(split(before[before.count - 1]).count - 1 - lead, 0), cols - 1)
        let last = rows.count - 1, blank = Array(repeating: "", count: cols)
        var leave = false

        switch c {
        case .rowAbove: row = max(row, 1); rows.insert(blank, at: row)
        case .rowBelow: row += 1; rows.insert(blank, at: row)
        case .colLeft, .colRight:
            if c == .colRight { col += 1 }
            for i in rows.indices { rows[i].insert("", at: col) }
            align.insert("", at: col)
        case .deleteRow:
            guard row > 0 else { return nil }
            rows.remove(at: row); row = min(row, rows.count - 1)
        case .deleteCol:
            guard cols > 1 else { return nil }
            for i in rows.indices { rows[i].remove(at: col) }
            align.remove(at: col); col = min(col, cols - 2)
        case .rowUp:
            guard row > 1 else { return nil }
            rows.swapAt(row, row - 1); row -= 1
        case .rowDown:
            guard row > 0, row < last else { return nil }
            rows.swapAt(row, row + 1); row += 1
        case .colMoveLeft, .colMoveRight:
            let to = c == .colMoveLeft ? col - 1 : col + 1
            guard to >= 0, to < cols else { return nil }
            for i in rows.indices { rows[i].swapAt(col, to) }
            align.swapAt(col, to); col = to
        case .alignLeft: align[col] = "l"
        case .alignCenter: align[col] = "lr"
        case .alignRight: align[col] = "r"
        case .cellUp:
            guard row > 0 else { return nil }
            row -= 1
        case .cellDown:
            // Enter on an empty last row removes the row and leaves the table.
            if enter, row > 0, row == last, rows[row] == blank { rows.removeLast(); leave = true }
            else { if row == last { rows.append(blank) }; row += 1 }
        case .cellLeft:
            if col > 0 { col -= 1 } else if row > 0 { row -= 1; col = cols - 1 } else { return nil }
        case .cellRight:
            if col < cols - 1 { col += 1 } else { if row == last { rows.append(blank) }; row += 1; col = 0 }
        default: return nil
        }

        // Write the table again with even columns. Remember where each cell ends.
        let n = align.count
        let width = (0..<n).map { c in max(3, rows.map { $0[c].count }.max() ?? 0) }
        var out = "", ends: [[Int]] = []
        for (r, cellsInRow) in rows.enumerated() {
            var rowEnds: [Int] = []
            out += "|"
            for (i, cell) in cellsInRow.enumerated() {
                out += " " + cell
                rowEnds.append(len(out))
                out += String(repeating: " ", count: width[i] - cell.count) + " |"
            }
            ends.append(rowEnds)
            if r == 0 {
                out += "\n|" + (0..<n).map { i in
                    " " + (align[i].hasPrefix("l") ? ":" : "-") + String(repeating: "-", count: width[i] - 2) + (align[i].hasSuffix("r") ? ":" : "-") + " |"
                }.joined()
            }
            if r < rows.count - 1 { out += "\n" }
        }
        if leave { return Edit(range: range, text: out + "\n", selection: cursor(range.location + len(out) + 1)) }
        return Edit(range: range, text: out, selection: cursor(range.location + ends[row][col]))
    }
}
