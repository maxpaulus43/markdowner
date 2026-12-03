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
        XCTAssertEqual(markers("```swift\nlet a = 1\n```"), ["```swift", "```"])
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
        XCTAssertEqual(t.header, ["a", "b"])
        XCTAssertEqual(t.rows, [["**1**", "2"]])
        XCTAssertEqual(t.alignments[1], .right)
        guard case .image(let src, let alt) = d.blocks[1].kind else { return XCTFail("no image") }
        XCTAssertEqual([src, alt], ["pic.png", "alt"])
        guard case .mermaid(let code) = d.blocks[2].kind else { return XCTFail("no mermaid") }
        XCTAssertTrue(code.contains("A-->B"))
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
