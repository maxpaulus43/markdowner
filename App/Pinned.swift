import AppIntents
import CryptoKit
import Foundation
import WidgetKit

/// The notes that the home screen widget can show. The app and the widget both compile this file.
/// The widget cannot open the user's folders as the app can. So the app keeps a list of the notes that it opened,
/// with a copy of each note text, in the shared group folder. The widget draws a copy. A tick in the widget changes
/// the copy at once and goes on a waiting list. `sync` writes the waiting ticks into the real file: the widget
/// tries it, and the app does it each time it becomes active.
enum Pinned {
    static let group = "group.com.maxpaulus.Markdowner"
    static let changed = Notification.Name("PinnedChangedFile")
    /// All work on the real files runs here, one job at a time.
    static let queue = DispatchQueue(label: "pinned")
    /// Guards the copies, the list and the waiting list. A tick must not wait for a slow file on `queue`.
    private static let lock = NSLock()
    static var store: UserDefaults { UserDefaults(suiteName: group) ?? .standard }

    struct Note: Equatable {
        var path: String
        var name: String
    }

    /// The notes that the app opened, the newest first. The user picks one of them for a widget.
    static var notes: [Note] {
        get { (store.array(forKey: "notes") as? [[String]] ?? []).filter { $0.count == 2 }.map { Note(path: $0[0], name: $0[1]) } }
        set { store.set(newValue.map { [$0.path, $0.name] }, forKey: "notes") }
    }
    private static var bookmarks: [String: Data] {
        get { store.dictionary(forKey: "bookmarks") as? [String: Data] ?? [:] }
        set { store.set(newValue, forKey: "bookmarks") }
    }
    /// The note of "Show in Widget" in the app. All widgets show it, until the user picks a different note in a widget.
    static var pinnedPath: String { store.string(forKey: "path") ?? "" }
    static func isPinned(_ url: URL) -> Bool { pinnedPath == url.standardizedFileURL.path }

    /// The note for a widget. `pick` is the choice of that widget (Edit Widget), nil for no choice.
    /// The pinned note comes first. A choice that is not in `picks` was made after the pin: it ends the pin.
    static func note(_ pick: String?) -> Note? {
        let all = notes
        var pinned = all.first { $0.path == pinnedPath }
        guard let pick else { return pinned ?? all.first }
        if pinned != nil, !(store.stringArray(forKey: "picks") ?? []).contains(pick) { unpin(); pinned = nil }
        return pinned ?? all.first { $0.path == pick }
    }

    private static func copy(_ path: String) -> URL? {
        let name = SHA256.hash(data: Data(path.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appendingPathComponent(name + ".md")
    }
    static func text(_ path: String) -> String { copy(path).flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "" }
    private static func setText(_ path: String, _ new: String) { if let url = copy(path) { try? Data(new.utf8).write(to: url, options: .atomic) } }

    /// Changes from the widget and from Siri that are not in the real file yet: path, line number, the line text
    /// before the change, and the kind ("add", "remove"; no kind is a tick). For "add" the text is the new item.
    private static var waiting: [[String]] {
        get { (store.array(forKey: "waiting") as? [[String]] ?? []).filter { $0.count >= 3 } }
        set { store.set(newValue, forKey: "waiting") }
    }

    /// The app opened a note. Call off the main thread: a bookmark of a file on a network drive can take long.
    /// ponytail: the 30 newest notes. A widget whose note leaves the list shows "No note" until the app opens the note again.
    static func remember(_ url: URL, text: String) {
        let path = url.standardizedFileURL.path
        let mark = bookmarks[path] == nil ? try? url.bookmarkData() : nil
        lock.withLock {
            var list = notes.filter { $0.path != path }
            list.insert(Note(path: path, name: url.deletingPathExtension().lastPathComponent), at: 0)
            let keep = list.enumerated().filter { $0.offset < 30 || $0.element.path == pinnedPath }.map(\.element)
            for old in list where !keep.contains(old) { if let file = copy(old.path) { try? FileManager.default.removeItem(at: file) } }
            var marks = bookmarks.filter { key, _ in keep.contains { $0.path == key } }
            if let mark { marks[path] = mark }
            bookmarks = marks
            notes = keep
            if self.text(path) != text { setText(path, text) }
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// "Show in Widget". It keeps the choices that the widgets have now (`picks`), so `note` can see a later choice.
    static func pin(_ url: URL) {
        let path = url.standardizedFileURL.path
        WidgetCenter.shared.getCurrentConfigurations { result in
            let picks = ((try? result.get()) ?? []).compactMap { $0.widgetConfigurationIntent(of: PickNote.self)?.note?.id }
            store.set(picks, forKey: "picks")
            store.set(path, forKey: "path")
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    static func unpin() {
        store.removeObject(forKey: "path")
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// The app saved a note.
    static func update(_ url: URL, text new: String) {
        let path = url.standardizedFileURL.path
        let wrote = lock.withLock { () -> Bool in
            guard notes.contains(where: { $0.path == path }), text(path) != new else { return false }
            setText(path, new)
            return true
        }
        if wrote { WidgetCenter.shared.reloadAllTimelines() }
    }

    /// The real file. Nil when this process cannot get to it.
    static func url(_ path: String) -> URL? {
        guard let data = bookmarks[path] else { return nil }
        var stale = false
        return try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale)
    }

    /// Colors and font of the app, for the widget: "colors" (one number for each `Look.Part`, empty = Apple's colors),
    /// "font" (0 to 4, as the setting) and "family".
    static var look: [String: Any] {
        get { store.dictionary(forKey: "look") ?? [:] }
        set {
            guard !(newValue as NSDictionary).isEqual(to: look) else { return }
            store.set(newValue, forKey: "look")
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    // MARK: - Lines for the widget

    struct Line: Equatable {
        enum Kind: Equatable { case heading, todo(done: Bool), bullet, text }
        /// The line number in the note. A tick needs it.
        var number: Int
        var kind: Kind
        /// The line without its markdown mark at the start.
        var text: String
        /// The whole line as it is in the note.
        var raw: String
        /// Columns of white space before the mark (a tab is 4). A nested item has more.
        var indent = 0
        /// Nil when the line is not a checkbox.
        var done: Bool? { if case .todo(let done) = kind { done } else { nil } }
    }

    private static let lineRE = try! NSRegularExpression(pattern: "^[ \\t]*(?:(#{1,6})[ \\t]+|(?:[-*+]|\\d{1,9}[.)])[ \\t]+(\\[[ xX]\\])[ \\t]+|([-*+])[ \\t]+)")

    /// The first `max` lines that have text. Empty lines, code fences and rules are left out.
    static func lines(_ text: String, max: Int) -> [Line] {
        var out: [Line] = []
        for (i, raw) in text.components(separatedBy: "\n").enumerated() where out.count < max {
            let s = raw.trimmingCharacters(in: .whitespaces)
            if s.isEmpty || s.hasPrefix("```") || s.hasPrefix("---") { continue }
            let ns = raw as NSString
            guard let m = lineRE.firstMatch(in: raw, range: NSRange(location: 0, length: ns.length)) else {
                out.append(Line(number: i, kind: .text, text: s, raw: raw)); continue
            }
            let indent = raw.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            let rest = ns.substring(from: m.range.length)
            let box = m.range(at: 2)
            let kind: Line.Kind = m.range(at: 1).location != NSNotFound ? .heading
                : box.location != NSNotFound ? .todo(done: ns.character(at: box.location + 1) != 32) : .bullet
            out.append(Line(number: i, kind: kind, text: rest, raw: raw, indent: indent))
        }
        return out
    }

    // MARK: - Tick

    /// `text` with the box of line `number` ticked or unticked. `expect` is the line as the widget showed it.
    /// When the line moved, the one line with the same text is used. Nil when there is no such line: then nothing changes.
    static func toggled(_ text: String, line number: Int, expect: String, linked: Bool, sink: Bool = false) -> String? {
        let all = text.components(separatedBy: "\n")
        guard let at = find(all, number, expect) else { return nil }
        let ns = text as NSString
        let start = all[..<at].reduce(0) { $0 + ($1 as NSString).length + 1 }
        guard let m = lineRE.firstMatch(in: all[at], range: NSRange(location: 0, length: (all[at] as NSString).length)),
              m.range(at: 2).location != NSNotFound else { return nil }
        let box = NSRange(location: start + m.range(at: 2).location, length: 3)
        let edit = EditorCommands.toggleTodo(in: ns, box: box, linked: linked, sink: sink, selection: NSRange())
        return ns.replacingCharacters(in: edit.range, with: edit.text)
    }

    /// Where line `number` with the text `expect` is now. When the line moved, the one line with the same text is used.
    private static func find(_ all: [String], _ number: Int, _ expect: String) -> Int? {
        if all.indices.contains(number), all[number] == expect { return number }
        let same = all.indices.filter { all[$0] == expect }
        return same.count == 1 ? same[0] : nil
    }

    /// `text` with a new open checkbox `item`, below the last checkbox line. A note with no checkbox gets it at the end.
    /// ponytail: lines that belong to the last checkbox (nested bullets, more text) end up below the new item.
    static func added(_ text: String, item: String) -> String {
        var all = text.components(separatedBy: "\n")
        let new = "- [ ] " + item.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        if let last = lines(text, max: .max).last(where: { $0.done != nil }) { all.insert(new, at: last.number + 1) }
        else if all.last == "" { all.insert(new, at: all.count - 1) }
        else { all.append(new) }
        return all.joined(separator: "\n")
    }

    /// `text` without line `number`. Nil when the line is gone (see `find`).
    /// ponytail: only that one line. Items nested below it stay.
    static func removed(_ text: String, line number: Int, expect: String) -> String? {
        var all = text.components(separatedBy: "\n")
        guard let at = find(all, number, expect) else { return nil }
        all.remove(at: at)
        return all.joined(separator: "\n")
    }

    /// One entry of the waiting list done on `text`. Nil when its line is gone.
    private static func applied(_ w: [String], to text: String) -> String? {
        switch w.count > 3 ? w[3] : "" {
        case "add": added(text, item: w[2])
        case "remove": removed(text, line: Int(w[1]) ?? -1, expect: w[2])
        default: toggled(text, line: Int(w[1]) ?? -1, expect: w[2], linked: store.bool(forKey: "linked"), sink: store.bool(forKey: "sink"))
        }
    }

    /// A change from the widget or from Siri. It changes the copy and puts the change on the waiting list.
    /// Call `sync` after it. False when the line is gone: then nothing changes.
    @discardableResult
    static func change(_ path: String, line: Int = 0, _ expect: String, kind: String = "") -> Bool {
        lock.withLock {
            let entry = [path, String(line), expect, kind]
            guard let new = applied(entry, to: text(path)) else { return false }
            setText(path, new)
            waiting.append(entry)
            return true
        }
    }

    /// A tap on a box in the widget. It returns at once; the file write follows.
    static func tick(_ path: String, line: Int, expect: String) {
        if change(path, line: line, expect) { sync([path], wait: 0) }
    }

    /// The notes that the app brings up to date when it becomes active.
    /// ponytail: only notes with waiting ticks and the pinned note. The copy of another note gets new text
    /// when the app opens the note or when the widget itself can read the file.
    static var due: [String] { Array(Set(waiting.map { $0[0] } + [pinnedPath].filter { !$0.isEmpty })) }

    /// Writes the waiting changes into the real file, then takes the file text as the new copy.
    /// Returns true when it changed the file. Does nothing when this process cannot open the file.
    private static func syncNow(_ path: String) -> Bool {
        guard let url = url(path) else { return false }
        let file = NoteFile(url: url)
        guard let disk = try? file.load() else { return false }
        func apply(_ ticks: [[String]], to text: String) -> String { ticks.reduce(text) { applied($1, to: $0) ?? $0 } }
        let ticks = lock.withLock { waiting.filter { $0[0] == path } }
        let new = apply(ticks, to: disk)
        if new != disk { guard (try? file.save(new)) == .saved else { return false } }
        lock.withLock {
            // Ticks that came while the file was written stay on the list and stay in the copy.
            var mine = 0
            let all = waiting
            let rest = all.filter { w in
                guard w[0] == path else { return true }
                mine += 1
                return mine > ticks.count
            }
            waiting = rest
            let shown = apply(rest.filter { $0[0] == path }, to: new)
            if shown != text(path) { setText(path, shown); WidgetCenter.shared.reloadAllTimelines() }
        }
        return new != disk
    }

    /// `syncNow` for each path, off the calling thread. Waits at most `wait` seconds: a file on a network drive can take long.
    /// With 0 it does not wait and the work goes on. True when a file changed in that time.
    @discardableResult
    static func sync(_ paths: [String], wait: TimeInterval) -> Bool {
        let done = DispatchSemaphore(value: 0)
        var wrote = false
        queue.async { for path in paths where syncNow(path) { wrote = true }; done.signal() }
        return done.wait(timeout: .now() + wait) == .success && wrote
    }
}

// MARK: - The choice of a widget (long press > Edit Widget)

struct NoteEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Note"
    static var defaultQuery = NoteQuery()
    /// The path of the file.
    var id: String
    var name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
    init(_ note: Pinned.Note) { id = note.path; name = note.name }
}

struct NoteQuery: EntityQuery {
    func entities(for ids: [String]) async throws -> [NoteEntity] { Pinned.notes.filter { ids.contains($0.path) }.map(NoteEntity.init) }
    func suggestedEntities() async throws -> [NoteEntity] { Pinned.notes.map(NoteEntity.init) }
}

struct PickNote: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Note"
    static var description = IntentDescription("Pick the note that the widget shows. The list has the notes that you opened in Markdowner.")
    /// No choice: the note of "Show in Widget" in the app, or the newest note.
    @Parameter(title: "Note") var note: NoteEntity?
}
