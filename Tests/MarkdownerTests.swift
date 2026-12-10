import XCTest
@testable import Markdowner

final class StylerTests: XCTestCase {
    private func style(_ s: String) -> StyledDoc { MarkdownStyler().style(s) }
    private func markers(_ s: String) -> [String] {
        style(s).spans.flatMap(\.markers).sorted { $0.location < $1.location }.map { (s as NSString).substring(with: $0) }
    }

    func testInlineMarkers() {
        XCTAssertEqual(markers("a **bold** b"), ["**", "**"])
        XCTAssertEqual(markers("a *it* ~~s~~ `c`"), ["*", "*", "~~", "~~", "`", "`"])
        XCTAssertEqual(markers("see [text](http://x.y) now"), ["[", "](http://x.y)"])
        XCTAssertEqual(markers("H<sub>2</sub>O"), ["<sub>", "</sub>"])
    }

    func testOffsetsWithNonASCIIAndSecondLine() {
        // é is 2 UTF-8 bytes, 😀 is 4 bytes and 2 UTF-16 units. Offsets must still hit the stars.
        XCTAssertEqual(markers("é😀 **b**\nline two **c** end"), ["**", "**", "**", "**"])
    }

    func testRevealRangeCoversWholeElement() {
        let d = style("a **bold** b")
        XCTAssertEqual(d.spans.first?.reveal, NSRange(location: 2, length: 8))
    }

    func testBlockMarkers() {
        XCTAssertEqual(markers("## Title"), ["## "])
        XCTAssertEqual(markers("> [!NOTE]\n> hi"), ["> ", "[!", "]", "> "])
        XCTAssertEqual(markers("Title\n---"), ["---"])
    }

    func testCodeBlockIsABlockWithColors() {
        let d = style("```swift\nlet a = \"s\" // c\n```")
        guard case .code(let text, let lang) = d.blocks.first?.kind else { return XCTFail("no code block") }
        XCTAssertEqual([text, lang], ["let a = \"s\" // c\n", "swift"])
        XCTAssertEqual(Highlighter.tokens("let a = \"s\" // c", language: "swift").map(\.range.location), [0, 8, 12])
        // A theme with a wrong number of colors falls back to the system colors without a message.
        // The fixed themes have no number for `bold`: `Look.load` gives it the text color.
        for t in Look.presets { XCTAssertEqual(t.colors.count, Look.Part.bold.rawValue, t.name) }
    }

    /// A table inside a list item has spaces before it. The whole first line must get the height of the table view.
    func testBlockInsideListReservesHeight() {
        let s = "- item\n\n  | a | b |\n  |---|---|\n  | 1 | 2 |\n"
        let d = style(s)
        XCTAssertEqual(d.blocks.count, 1)
        let out = NSMutableAttributedString(string: s)
        d.apply(to: out, in: NSRange(location: 0, length: out.length), theme: Theme(), revealed: { _ in false }, blockHeight: { _ in 99 })
        let lineStart = (s as NSString).range(of: "  | a").location
        XCTAssertEqual((out.attribute(.paragraphStyle, at: lineStart, effectiveRange: nil) as? NSParagraphStyle)?.minimumLineHeight, 99)
    }

    func testBulletsAndTodoBoxes() {
        let s = "- a\n- [ ] b\n- [x] c"
        let kinds = style(s).ops.compactMap { op in (op.attrs[.mdBullet] as? String).map { "\($0) " + (s as NSString).substring(with: op.range) } }
        XCTAssertEqual(kinds, ["dot -", "todo [ ]", "done [x]"])
    }

    func testHeadingsForContents() {
        let d = style("# One\n\ntext\n\n## Two")
        XCTAssertEqual(d.headings.map(\.title), ["One", "Two"])
        XCTAssertEqual(d.headings.map(\.level), [1, 2])
        XCTAssertEqual(d.headings.map(\.location), [0, 13])
    }

    func testOverlayBlocks() {
        let d = style("| a | b |\n|---|--:|\n| **1** | 2 |\n\n![alt](pic.png)\n\n```mermaid\ngraph LR\nA-->B\n```\n")
        XCTAssertEqual(d.blocks.count, 3)
        guard case .table(let t) = d.blocks[0].kind else { return XCTFail("no table") }
        XCTAssertEqual(t.rows, [["a", "b"], ["**1**", "2"]])
        XCTAssertEqual(t.align, ["", "r"])
        guard case .image(let src, let alt) = d.blocks[1].kind else { return XCTFail("no image") }
        XCTAssertEqual([src, alt], ["pic.png", "alt"])
        guard case .mermaid(let code) = d.blocks[2].kind else { return XCTFail("no mermaid") }
        XCTAssertTrue(code.contains("A-->B"))
        // A picture in a line with text: only the picture text is the block.
        let i = style("- see: ![](a.png)\n")
        XCTAssertEqual(i.blocks.map(\.range), [NSRange(location: 7, length: 10)])
        XCTAssertEqual(i.blocks.first?.inline, true)
    }

    func testMath() {
        let s = "Cost $5 and $10. Real $a_1 + b$ and `$c$` and **$x^2$**.\n\n$$\n\\frac{1}{2}\n$$\n\n```math\nx\n```\n"
        let d = style(s)
        XCTAssertEqual(d.spans.compactMap(\.math), ["a_1 + b", "x^2"])
        // The whole formula hides, and the _ in it is not an italic mark.
        XCTAssertTrue(markers(s).contains("$a_1 + b$"))
        XCTAssertFalse(markers(s).contains("_"))
        XCTAssertTrue(markers(s).contains("**"))
        let tex = d.blocks.compactMap { b -> String? in if case .math(let t) = b.kind { return t } else { return nil } }
        XCTAssertEqual(tex.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }, ["\\frac{1}{2}", "x"])
        // A table cell keeps the formula text.
        XCTAssertEqual(MarkdownStyler().render("a $x$ **b**").string, "a $x$ b")
    }

    /// The fast path for typing must give the same result as a full restyle.
    func testIncrementalUpdateMatchesFullStyle() {
        func dump(_ d: StyledDoc) -> [String] {
            d.ops.map { "op \($0.range) \($0.attrs.keys.map(\.rawValue).sorted())" }
                + d.spans.map { "span \($0.reveal) \($0.markers)" } + d.blocks.map { "block \($0.range) \($0.key)" }
                + d.headings.map { "h\($0.level) \($0.title) \($0.location)" } + d.topLevel.map { "top \($0)" }
        }
        var text = "# One\n\nA **bold** para.\n\n- item\n- two\n\n> [!NOTE]\n> hi\n\n```\ncode\n```\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\nlast *one*\n"
        let styler = MarkdownStyler()
        var doc = styler.style(text)
        // (location, length to delete, text to insert)
        let edits: [(Int, Int, String)] = [
            (11, 0, "x"), (0, 2, ""), (0, 0, "## "), (20, 0, "\n\n"), (30, 3, "`c`"), (text.count - 2, 0, " and **more**"),
            (40, 0, "\n```\n"), (5, 0, "\n| x |\n|---|\n| y |\n"), (0, 10, ""), (15, 0, "😀é"), (2, 30, "> q\n"),
        ]
        var fast = 0
        for (loc, del, ins) in edits {
            let ns = NSMutableString(string: text)
            let r = NSRange(location: min(loc, ns.length), length: min(del, ns.length - min(loc, ns.length)))
            ns.replaceCharacters(in: r, with: ins)
            text = ns as String
            let edited = NSRange(location: r.location, length: (ins as NSString).length)
            if styler.update(&doc, text: ns, edited: edited, delta: edited.length - r.length) != nil { fast += 1 } else { doc = styler.style(text) }
            XCTAssertEqual(dump(doc), dump(MarkdownStyler().style(text)), "after edit at \(loc)")
        }
        XCTAssertGreaterThan(fast, edits.count / 2, "the fast path should handle most edits")
    }

    func testRenderRemovesMarkers() {
        XCTAssertEqual(MarkdownStyler().render("a **b** `c`").string, "a b c")
    }
}

final class NoteFileTests: XCTestCase {
    private var url: URL!

    override func setUpWithError() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("note.md")
        try "v1".write(to: url, atomically: true, encoding: .utf8)
    }

    private func otherDeviceWrites(_ s: String) throws { try s.write(to: url, atomically: true, encoding: .utf8) }
    private func disk() throws -> String { try String(contentsOf: url, encoding: .utf8) }

    func testNoChange() throws {
        let f = NoteFile(url: url)
        XCTAssertEqual(try f.load(), "v1")
        XCTAssertEqual(try f.check(current: "v1 mine"), .none)
    }

    func testOtherDeviceChangedAndNoLocalEditsReloads() throws {
        let f = NoteFile(url: url)
        _ = try f.load()
        try otherDeviceWrites("v2 theirs")
        XCTAssertEqual(try f.check(current: "v1"), .reload("v2 theirs"))
    }

    func testBothChangedIsConflict() throws {
        let f = NoteFile(url: url)
        _ = try f.load()
        try otherDeviceWrites("v2 theirs")
        XCTAssertEqual(try f.check(current: "v1 mine"), .conflict("v2 theirs"))
    }

    func testSaveNeverOverwritesOtherDevice() throws {
        let f = NoteFile(url: url)
        _ = try f.load()
        XCTAssertEqual(try f.save("v1 mine"), .saved)
        try otherDeviceWrites("v2 theirs")
        XCTAssertEqual(try f.save("v1 mine again"), .conflict("v2 theirs"))
        XCTAssertEqual(try disk(), "v2 theirs")
    }

    func testKeepBoth() throws {
        let f = NoteFile(url: url)
        _ = try f.load()
        try otherDeviceWrites("v2 theirs")
        let copy = try f.writeCopy(of: "v2 theirs")
        try f.overwrite(with: "v1 mine")
        XCTAssertEqual(try disk(), "v1 mine")
        XCTAssertEqual(try String(contentsOf: copy, encoding: .utf8), "v2 theirs")
        XCTAssertEqual(try f.check(current: "v1 mine"), .none)
    }
}

final class PasteTests: XCTestCase {
    /// Formatted text of the clipboard becomes markdown. nil: the plain text is the better paste.
    func testHTMLBecomesMarkdown() {
        let cases: [(String, String?)] = [
            ("<h1>Title</h1><p>Some <b>bold</b>, <i>italic </i>and a <a href=\"https://a.b\">link</a>.</p><ul><li>One</li><li>Two<ul><li>Deep</li></ul></li></ul><ol><li>First</li></ol>",
             "# Title\n\nSome **bold**, _italic_ and a [link](https://a.b).\n\n- One\n- Two\n    - Deep\n\n1. First"),
            // Google Docs: no <b> for bold, and a <b> with normal weight around all.
            ("<meta charset='utf-8'><b style=\"font-weight:normal;\" id=\"docs-internal-guid-1\"><h2><span style=\"font-weight:700\">Plan</span></h2><p dir=\"ltr\"><span style=\"font-weight:700;white-space:pre-wrap;\">Bold </span><span style=\"font-weight:400;font-style:italic;white-space:pre-wrap;\">slanted</span></p></b>",
             "## Plan\n\n**Bold** _slanted_"),
            ("<table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>x|y</td></tr></table>", "| A | B |\n| --- | --- |\n| 1 | x\\|y |"),
            ("<pre><code class=\"language-swift\">let a = 1\n</code></pre><blockquote><p>Said <code>so</code></p></blockquote>", "```swift\nlet a = 1\n```\n\n> Said `so`"),
            ("<ul><li><input type=\"checkbox\" checked> Done</li><li><input type=\"checkbox\"> Open</li></ul>", "- [x] Done\n- [ ] Open"),
            ("<p>just text</p><p>more text</p>", nil),
            ("<div style=\"white-space: pre;\"><div><span style=\"font-weight:bold\">let</span> a</div></div>", nil), // code from VS Code
        ]
        for (html, want) in cases {
            let done = expectation(description: html)
            Paste.markdown(html: html) { XCTAssertEqual($0, want); done.fulfill() }
        }
        waitForExpectations(timeout: 30)
    }
}

final class ExportTests: XCTestCase {
    /// EPUB: the zip starts with the file `mimetype`, not compressed. The other files are compressed and all are in the list.
    func testZip() {
        let long = Data(String(repeating: "word ", count: 200).utf8)
        let zip = Export.zip([("mimetype", Data("application/epub+zip".utf8)), ("a/b.txt", long)])
        XCTAssertEqual([UInt8](zip.prefix(4)), [0x50, 0x4b, 3, 4])
        XCTAssertEqual(String(decoding: zip[30..<58], as: UTF8.self), "mimetypeapplication/epub+zip")
        XCTAssertLessThan(zip.count, long.count)
        XCTAssertEqual([UInt8](zip.suffix(22).prefix(12)), [0x50, 0x4b, 5, 6, 0, 0, 0, 0, 2, 0, 2, 0])
        XCTAssertEqual([UInt8](zip.suffix(10).prefix(4)), [107, 0, 0, 0]) // the list: 46 bytes for each file plus the two names
    }
}

final class EditorCommandTests: XCTestCase {
    /// "|" marks the cursor in the input and in the expected result.
    private func run(_ input: String, _ f: (NSString, NSRange) -> Edit?) -> String? {
        let at = (input as NSString).range(of: "|||").location
        let text = NSMutableString(string: input.replacingOccurrences(of: "|||", with: ""))
        guard let e = f(text, NSRange(location: at, length: 0)) else { return nil }
        text.replaceCharacters(in: e.range, with: e.text)
        text.insert("|||", at: e.selection.location)
        return text as String
    }
    private func enter(_ s: String) -> String? { run(s) { EditorCommands.newline(in: $0, at: $1) } }
    private func cmd(_ c: Command, _ s: String) -> String? { run(s) { EditorCommands.edit(c, in: $0, selection: $1) } }

    func testEnterContinuesLists() {
        XCTAssertEqual(enter("- a|||"), "- a\n- |||")
        XCTAssertEqual(enter("  * a|||b"), "  * a\n  * |||b")
        XCTAssertEqual(enter("9. a|||"), "9. a\n10. |||")
        XCTAssertEqual(enter("- [x] a|||"), "- [x] a\n- [ ] |||")
        XCTAssertEqual(enter("> a|||"), "> a\n> |||")
        XCTAssertEqual(enter("- a\n- |||"), "- a\n|||") // empty item ends the list
        XCTAssertEqual(enter("- a\n    - b\n    - |||"), "- a\n    - b\n- |||") // a nested empty item goes one level out
        XCTAssertEqual(enter("- [ ] a\n  - [ ] |||"), "- [ ] a\n- [ ] |||")
        XCTAssertNil(enter("plain|||"))
        XCTAssertEqual(enter("1. a|||\n2. b\n   more\n3. c\n\n4. d"), "1. a\n2. |||\n3. b\n   more\n4. c\n\n4. d") // items below go up by one
        XCTAssertEqual(enter("1. a|||\n1. b"), "1. a\n2. |||\n1. b") // a list that does not count up stays as it is
    }

    func testLinkedTodoBoxes() {
        /// Taps the box on the line that has "@". Returns the text after the tap.
        func tap(_ input: String, linked: Bool = true) -> String {
            let at = (input as NSString).range(of: "@").location
            let text = NSMutableString(string: input.replacingOccurrences(of: "@", with: ""))
            let line = EditorCommands.lines(text, NSRange(location: at, length: 0))
            let box = NSRange(location: text.range(of: "[", range: line).location, length: 3)
            let e = EditorCommands.toggleTodo(in: text, box: box, linked: linked, selection: NSRange())
            text.replaceCharacters(in: e.range, with: e.text)
            return text as String
        }
        XCTAssertEqual(tap("- [ ] a@\n  - [ ] b\n    - [ ] c\n- [ ] d"), "- [x] a\n  - [x] b\n    - [x] c\n- [ ] d") // parent ticks all below
        XCTAssertEqual(tap("- [ ] a\n  - [ ] b@\n  - [x] c"), "- [x] a\n  - [x] b\n  - [x] c") // last child ticks the parent
        XCTAssertEqual(tap("- [x] a\n  - [x] b\n  - [x] c@"), "- [ ] a\n  - [x] b\n  - [ ] c") // open child opens the parent
        XCTAssertEqual(tap("- [ ] a\n  - [ ] b@\n  - [ ] c"), "- [ ] a\n  - [x] b\n  - [ ] c")
        XCTAssertEqual(tap("- [ ] a@\n  - [ ] b", linked: false), "- [x] a\n  - [ ] b")
        XCTAssertEqual(tap("text\n\n1. [x] a@\n\n   - [x] b\n\nend"), "text\n\n1. [ ] a\n\n   - [ ] b\n\nend")
    }

    func testIndentRenumbersAList() {
        func run(_ c: Command, _ text: String, at: Int) -> String {
            let ns = text as NSString, e = EditorCommands.edit(c, in: ns, selection: NSRange(location: at, length: 0))!
            return ns.replacingCharacters(in: e.range, with: e.text)
        }
        XCTAssertEqual(run(.indent, "1. a\n2. b\n3. c\n4. d", at: 6), "1. a\n    1. b\n2. c\n3. d")
        XCTAssertEqual(run(.indent, "1. a\n    1. x\n2. b\n3. c", at: 16), "1. a\n    1. x\n    2. b\n2. c")
        XCTAssertEqual(run(.outdent, "1. a\n    1. x\n    2. y\n2. b", at: 10), "1. a\n2. x\n    1. y\n3. b")
        XCTAssertEqual(run(.indent, "1. a\n1. b\n1. c", at: 6), "1. a\n    1. b\n1. c") // same number on each item: stays
        XCTAssertEqual(run(.indent, "5. a\n\n- x\n- y", at: 10), "5. a\n\n- x\n    - y")
        // The cursor stays behind the same letter when a number gets shorter.
        let ns = "9. a\n10. b\n11. c" as NSString, e = EditorCommands.edit(.indent, in: ns, selection: NSRange(location: 10, length: 0))!
        XCTAssertEqual(ns.replacingCharacters(in: e.range, with: e.text), "9. a\n    1. b\n10. c")
        XCTAssertEqual(e.selection, NSRange(location: 13, length: 0))
    }

    func testTabKeyOnlyInAList() {
        let text = "plain\n- item\n    1. nested\n- [ ] todo" as NSString
        XCTAssertFalse(EditorCommands.inList(text, NSRange(location: 2, length: 0)))
        for at in [8, 20, text.length] { XCTAssertTrue(EditorCommands.inList(text, NSRange(location: at, length: 0))) }
    }

    func testEnterAfterDashesMakesASeparator() {
        XCTAssertEqual(enter("text\n---|||"), "text\n\n---\n|||")
        XCTAssertNil(enter("text\n\n---|||"))
        XCTAssertNil(enter("---\ntitle: x\n---|||")) // front matter stays as it is
    }

    func testMarkKeyInsideTheElementRemovesIt() {
        XCTAssertEqual(cmd(.bold, "a **bo|||ld** c"), "a bo|||ld c")
        XCTAssertEqual(cmd(.bold, "**bold**|||"), "bold|||") // the cursor after the hidden marks
        XCTAssertEqual(cmd(.italic, "_a **b|||** c_"), "a **b|||** c")
        XCTAssertEqual(cmd(.italic, "*sl|||ant*"), "sl|||ant")
        XCTAssertEqual(cmd(.italic, "**b|||old**"), "**b_|||_old**") // bold is not italic
        XCTAssertEqual(cmd(.strike, "~~o|||ld~~"), "o|||ld")
        XCTAssertEqual(cmd(.code, "`c|||ode`"), "c|||ode")
        XCTAssertEqual(cmd(.bold, "**a** b||| **c**"), "**a** b**|||** **c**") // between two elements
    }

    func testTickedItemsGoToTheBottom() {
        func tap(_ input: String) -> String {
            let at = (input as NSString).range(of: "@").location
            let text = NSMutableString(string: input.replacingOccurrences(of: "@", with: ""))
            let box = NSRange(location: text.range(of: "[", range: EditorCommands.lines(text, NSRange(location: at, length: 0))).location, length: 3)
            let e = EditorCommands.toggleTodo(in: text, box: box, linked: true, sink: true, selection: NSRange())
            text.replaceCharacters(in: e.range, with: e.text)
            return text as String
        }
        XCTAssertEqual(tap("- [ ] a@\n  - note\n- [ ] b\n- [x] c\n\ntext"), "- [ ] b\n- [x] a\n  - note\n- [x] c\n\ntext") // nested lines move with the item
        XCTAssertEqual(tap("- [ ] a\n- [x] b\n- [x] c@"), "- [ ] a\n- [ ] c\n- [x] b") // an open item goes back up
        XCTAssertEqual(tap("- [ ] p\n  - [ ] x@\n- [ ] q"), "- [ ] q\n- [x] p\n  - [x] x") // the last child ticks the parent, and the parent moves
        XCTAssertEqual(tap("Todo:\n- [ ] a@\n- [ ] b"), "Todo:\n- [ ] b\n- [x] a")
        // The cursor stays in its line.
        let e = EditorCommands.toggleTodo(in: "- [ ] a\n- [ ] b", box: NSRange(location: 2, length: 3), linked: true, sink: true, selection: NSRange(location: 7, length: 0))
        XCTAssertEqual(e.selection, NSRange(location: 15, length: 0))
        XCTAssertEqual(Pinned.toggled("- [ ] a\n- [ ] b", line: 0, expect: "- [ ] a", linked: true, sink: true), "- [ ] b\n- [x] a")
    }

    func testButtons() {
        XCTAssertEqual(cmd(.bold, "a |||b"), "a **|||**b")
        // Spaces at the ends of the selection stay outside the marks.
        let spaced = EditorCommands.edit(.bold, in: "a  b c  d", selection: NSRange(location: 1, length: 7))
        XCTAssertEqual(spaced?.range, NSRange(location: 3, length: 3))
        XCTAssertEqual(spaced?.text, "**b c**")
        XCTAssertEqual(spaced?.selection, NSRange(location: 5, length: 3))
        XCTAssertEqual(cmd(.todo, "a|||"), "- [ ] a|||")
        XCTAssertEqual(cmd(.todo, "- [ ] a|||"), "a|||")
        XCTAssertEqual(cmd(.heading, "# a|||"), "## a|||")
        XCTAssertEqual(cmd(.lineDown, "a|||\nb"), "b\na|||")
        XCTAssertEqual(cmd(.indent, "- a|||"), "    - a|||")
    }

    func testTableCommands() {
        let t = "| a | b |\n|---|:-:|\n| 1||| | 2 |"
        XCTAssertEqual(cmd(.rowBelow, t), "| a   | b   |\n| --- | :-: |\n| 1   | 2   |\n| |||    |     |")
        XCTAssertEqual(cmd(.colRight, t), "| a   |     | b   |\n| --- | --- | :-: |\n| 1   | |||    | 2   |")
        XCTAssertEqual(cmd(.deleteCol, t), "| b   |\n| :-: |\n| 2||| |".replacingOccurrences(of: "2||| ", with: "2|||   "))
        XCTAssertEqual(cmd(.cellRight, t), "| a   | b   |\n| --- | :-: |\n| 1   | 2||| |".replacingOccurrences(of: "2||| ", with: "2|||   "))
        XCTAssertEqual(enter(t), "| a   | b   |\n| --- | :-: |\n| 1   | 2   |\n| |||    |     |")
        XCTAssertNil(cmd(.rowBelow, "no | table|||"))
    }

    /// The table editor reads a table and writes it back. Nothing the user typed may change.
    func testTableMoveAndDelete() {
        var t = TableModel(rows: [["a", "b", "c", "d"], ["1", "2", "3", "4"]], align: ["l", "", "r", ""])
        XCTAssertEqual(t.move(0...1, to: 4, rows: false), 2...3)
        XCTAssertEqual(t.rows, [["c", "d", "a", "b"], ["3", "4", "1", "2"]])
        XCTAssertEqual(t.align, ["r", "", "l", ""])
        XCTAssertEqual(t.move(2...3, to: 3, rows: false), 2...3) // a drop on itself changes nothing
        XCTAssertEqual(t.move(1...1, to: 0, rows: true), 0...0)
        XCTAssertEqual(t.rows[0], ["3", "4", "1", "2"])
        t.delete(1...2, rows: false)
        XCTAssertEqual(t.rows, [["3", "2"], ["c", "b"]])
        XCTAssertEqual(t.align, ["r", ""])
    }

    func testTablePaste() {
        var t = TableModel(rows: [["a", "b"], ["1", "2"]], align: ["l", ""])
        t.paste("x", rows: 0...1, cols: 1...1) // one value fills the block
        XCTAssertEqual(t.rows, [["a", "x"], ["1", "x"]])
        t.paste("p\tq\r\nr\ts\n", rows: 1...1, cols: 1...1) // many values: the table grows
        XCTAssertEqual(t.rows, [["a", "x", ""], ["1", "p", "q"], ["", "r", "s"]])
        XCTAssertEqual(t.align, ["l", "", ""])
    }

    func testTableModelRoundTrip() {
        let src = "| a \\| b | *c* |\n| :-- | --: |\n| `x` | <b>y</b> |"
        let t = TableModel(markdown: src)!
        XCTAssertEqual(t.rows, [["a | b", "*c*"], ["`x`", "<b>y</b>"]])
        XCTAssertEqual(t.markdown().text, "| a \\| b | *c*      |\n| :----- | -------: |\n| `x`    | <b>y</b> |")
        XCTAssertEqual(TableModel(markdown: t.markdown().text), t)
        // Inside a list or a quote the lines have a prefix.
        XCTAssertEqual(TableModel(markdown: "| a |\n  |---|\n  | 1 |")?.rows, [["a"], ["1"]])
        XCTAssertEqual(TableModel(markdown: "| a |\n> |---|\n> | 1 |")?.rows, [["a"], ["1"]])
    }

    func testSelectionDropsMarksAtItsEnds() {
        let text = "`test like this`\n"
        let doc = MarkdownStyler().style(text)
        let got = EditorCommands.trim(NSRange(location: 0, length: 17), markers: doc.spans.flatMap(\.markers), in: text as NSString)
        XCTAssertEqual((text as NSString).substring(with: got), "test like this")
    }

    func testShortcutsAreUnique() {
        XCTAssertEqual(Set(Shortcut.all.map(\.keys)).count, Shortcut.all.count)
        XCTAssertEqual(Shortcut.all.first { $0.command == .strike }?.keys, "⇧⌘X")
        // A change from Settings shows in `current`. Reset brings the default back.
        Shortcut.set(.bold, input: "j", flags: [.command, .control])
        XCTAssertEqual(Shortcut.current.first { $0.command == .bold }?.keys, "⌃⌘J")
        XCTAssertEqual(Shortcut.current.map { "\($0.command)" }, Shortcut.all.map { "\($0.command)" })
        // The name of an arrow key keeps its spelling. Letters go to lower case.
        Shortcut.set(.indent, input: UIKeyCommand.inputRightArrow.lowercased(), flags: [.command, .alternate])
        XCTAssertEqual(Shortcut.current.first { $0.command == .indent }?.keys, "⌥⌘→")
        XCTAssertEqual(Shortcut.clean("B"), "b")
        Shortcut.reset()
        // "<br>" in a cell is a line break: the row gets higher.
        let one = TableView.Layout(TableModel(rows: [["a"], ["b c"]], align: [""]), styler: MarkdownStyler())
        let two = TableView.Layout(TableModel(rows: [["a"], ["b<br>c"]], align: [""]), styler: MarkdownStyler())
        XCTAssertGreaterThan(two.rowH[1], one.rowH[1])
        XCTAssertEqual(two.cells[1][0].string, "b\nc")
        XCTAssertEqual(EditorCommands.edit(.cellBreak, in: "ab", selection: NSRange(location: 1, length: 0))?.text, "<br>")
        XCTAssertEqual(Shortcut.current.first { $0.command == .bold }?.keys, "⌘B")
    }

    func testPictureFolderAndLink() {
        XCTAssertEqual(EditorCommands.pictureFolder(mode: 0, custom: "x", note: "Trip"), "")
        XCTAssertEqual(EditorCommands.pictureFolder(mode: 1, custom: "", note: "Trip"), "assets")
        XCTAssertEqual(EditorCommands.pictureFolder(mode: 2, custom: "", note: "My trip"), "My trip.assets")
        XCTAssertEqual(EditorCommands.pictureFolder(mode: 3, custom: " ./pics/2026/ ", note: "Trip"), "pics/2026")
        XCTAssertEqual(EditorCommands.pictureFolder(mode: 3, custom: "../other", note: "Trip"), "") // must stay below the note's folder
        // In a line with text the picture gets its own paragraph. A space in the path is encoded.
        let e = EditorCommands.picture("My trip.assets/a.jpg", in: "abc\ndef", selection: NSRange(location: 1, length: 0))
        XCTAssertEqual(e.range, NSRange(location: 3, length: 0))
        XCTAssertEqual(e.text, "\n\n![](My%20trip.assets/a.jpg)\n")
        XCTAssertEqual(EditorCommands.picture("a.png", in: "", selection: NSRange(location: 0, length: 0)).text, "![](a.png)\n")
    }

    func testWidgetLinesAndTick() {
        let note = "# List\n\n- [ ] Milk\n  - [ ] Oat\n- [x] Bread\nPlain **text**\n"
        let lines = Pinned.lines(note, max: 10)
        XCTAssertEqual(lines.map(\.kind), [.heading, .todo(done: false), .todo(done: false), .todo(done: true), .text])
        XCTAssertEqual(lines.map(\.number), [0, 2, 3, 4, 5])
        XCTAssertEqual(lines[1].text, "Milk")
        XCTAssertEqual(lines.map(\.indent), [0, 0, 2, 0, 0])
        // A tick on the parent ticks the nested box too (linked).
        XCTAssertEqual(Pinned.toggled(note, line: 2, expect: "- [ ] Milk", linked: true), "# List\n\n- [x] Milk\n  - [x] Oat\n- [x] Bread\nPlain **text**\n")
        // The line moved down by one: the tick finds it by its text.
        XCTAssertEqual(Pinned.toggled("new\n" + note, line: 4, expect: "- [x] Bread", linked: false), "new\n# List\n\n- [ ] Milk\n  - [ ] Oat\n- [ ] Bread\nPlain **text**\n")
        // The line is gone: no change.
        XCTAssertNil(Pinned.toggled(note, line: 2, expect: "- [ ] Eggs", linked: false))
    }

    func testTodoListAddAndRemove() {
        let note = "# List\n\n- [ ] Milk\n  - [x] Oat\n\nPlain\n"
        // A new item goes below the last checkbox, also a nested one.
        XCTAssertEqual(Pinned.added(note, item: " Eggs\nand ham "), "# List\n\n- [ ] Milk\n  - [x] Oat\n- [ ] Eggs and ham\n\nPlain\n")
        // No checkbox in the note: the end, and the note keeps its last line end.
        XCTAssertEqual(Pinned.added("Plain\n", item: "Eggs"), "Plain\n- [ ] Eggs\n")
        XCTAssertEqual(Pinned.added("", item: "Eggs"), "- [ ] Eggs\n")
        // Remove takes one line, finds a line that moved, and does nothing when the line is gone.
        XCTAssertEqual(Pinned.removed(note, line: 2, expect: "- [ ] Milk"), "# List\n\n  - [x] Oat\n\nPlain\n")
        XCTAssertEqual(Pinned.removed(note, line: 0, expect: "  - [x] Oat"), "# List\n\n- [ ] Milk\n\nPlain\n")
        XCTAssertNil(Pinned.removed(note, line: 2, expect: "- [ ] Eggs"))
        XCTAssertEqual(Pinned.lines(note, max: .max).map(\.done), [nil, false, true, nil])
    }

    func testFuzzySearch() {
        XCTAssertEqual(EditorCommands.fuzzy("pan", in: "Pancakes"), 0)
        XCTAssertEqual(EditorCommands.fuzzy("CAKE", in: "Pancakes"), 3)
        XCTAssertEqual(EditorCommands.fuzzy("pck", in: "Pancakes"), 103) // p, c, k with 3 other letters between them
        XCTAssertEqual(EditorCommands.fuzzy("big tab", in: "Big table"), 0)
        XCTAssertEqual(EditorCommands.fuzzy("cafe", in: "Café"), 0)
        XCTAssertNil(EditorCommands.fuzzy("xyz", in: "Pancakes"))
        XCTAssertNil(EditorCommands.fuzzy("", in: "Pancakes"))
    }

    func testShortcutKeysAreUnique() {
        // Table shortcuts work only in a table, so they can share keys with nothing but must be unique in the full list too.
        let keys = Shortcut.all.map(\.keys)
        XCTAssertEqual(keys.count, Set(keys).count)
        XCTAssertTrue(Shortcut.toggles.keys.allSatisfy(Shortcut.app.contains))
    }
}
