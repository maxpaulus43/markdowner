import AppIntents
import Foundation

/// Siri, Shortcuts and Spotlight: read, add, mark and remove the checkboxes of the note that the widget shows
/// (`Pinned.note(nil)`: the note of "Show in Widget", or the newest note). A change goes the way of a tick
/// in the widget (`Pinned.change`, then `sync`), so it also works while the file is out of reach.
enum TodoList {
    enum Problem: Error, CustomLocalizedStringResourceConvertible {
        case noNote, gone
        var localizedStringResource: LocalizedStringResource {
            switch self {
            case .noNote: "There is no list yet. Open a note in Markdowner and choose Show in Widget."
            case .gone: "That item is not on the list."
            }
        }
    }

    /// The note, with the newest text that this process can get.
    /// ponytail: waits 3 seconds at most for the file. A slow network drive gives the text of the last time.
    static func note() throws -> Pinned.Note {
        guard let note = Pinned.note(nil) else { throw Problem.noNote }
        Pinned.sync([note.path], wait: 3)
        return note
    }

    static func todos(_ path: String) -> [Pinned.Line] { Pinned.lines(Pinned.text(path), max: .max).filter { $0.done != nil } }

    /// The item text as Siri says it: no markdown marks.
    static func plain(_ text: String) -> String {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))).map { String($0.characters) } ?? text
    }

    /// The line of `item` now. An open item comes first when two items have the same text.
    static func line(_ item: TodoEntity, in path: String) throws -> Pinned.Line {
        let same = todos(path).filter { $0.text == item.id }
        guard let line = same.first(where: { $0.done == false }) ?? same.first else { throw Problem.gone }
        return line
    }

    /// After `Pinned.change`: write the file, tell an open note, give Siri the new item names.
    static func push(_ path: String) {
        if Pinned.sync([path], wait: 3) { DispatchQueue.main.async { NotificationCenter.default.post(name: Pinned.changed, object: nil) } }
        TodoShortcuts.updateAppShortcutParameters()
    }
}

struct TodoEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "To-Do"
    static var defaultQuery = TodoQuery()
    /// The item text without the checkbox. Not the line number: lines move.
    var id: String
    var done = false
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(TodoList.plain(id))", subtitle: done ? "Done" : nil)
    }
}

struct TodoQuery: EntityStringQuery {
    private func all() -> [TodoEntity] {
        guard let note = Pinned.note(nil) else { return [] }
        var seen = Set<String>()
        return TodoList.todos(note.path).filter { seen.insert($0.text).inserted }.map { TodoEntity(id: $0.text, done: $0.done == true) }
    }
    func entities(for ids: [String]) async throws -> [TodoEntity] { all().filter { ids.contains($0.id) } }
    func suggestedEntities() async throws -> [TodoEntity] { all() }
    func entities(matching string: String) async throws -> [TodoEntity] {
        all().filter { TodoList.plain($0.id).localizedCaseInsensitiveContains(string) }
    }
}

struct ReadTodos: AppIntent {
    static var title: LocalizedStringResource = "Read To-Do List"
    static var description = IntentDescription("Reads the open items of the note that the Markdowner widget shows.")

    func perform() async throws -> some ReturnsValue<[String]> & ProvidesDialog {
        let note = try TodoList.note()
        let open = TodoList.todos(note.path).filter { $0.done == false }.map { TodoList.plain($0.text) }
        let dialog: IntentDialog = open.isEmpty ? "Nothing is open on \(note.name)."
            : "\(open.count) open on \(note.name): \(open.formatted(.list(type: .and)))."
        return .result(value: open, dialog: dialog)
    }
}

struct AddTodo: AppIntent {
    static var title: LocalizedStringResource = "Add To-Do"
    static var description = IntentDescription("Adds an item to the note that the Markdowner widget shows.")
    static var parameterSummary: some ParameterSummary { Summary("Add \(\.$text) to the to-do list") }
    @Parameter(title: "Item", requestValueDialog: "What do you want to add?") var text: String

    func perform() async throws -> some ProvidesDialog {
        let item = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !item.isEmpty else { throw $text.needsValueError("What do you want to add?") }
        let note = try TodoList.note()
        Pinned.change(note.path, item, kind: "add")
        TodoList.push(note.path)
        return .result(dialog: "Added \(item) to \(note.name).")
    }
}

struct MarkTodo: AppIntent {
    static var title: LocalizedStringResource = "Mark To-Do as Done"
    static var description = IntentDescription("Ticks an item of the note that the Markdowner widget shows.")
    static var parameterSummary: some ParameterSummary { Summary("Mark \(\.$item) as done") }
    @Parameter(title: "Item", requestValueDialog: "Which item?") var item: TodoEntity

    func perform() async throws -> some ProvidesDialog {
        let note = try TodoList.note()
        let line = try TodoList.line(item, in: note.path)
        let name = TodoList.plain(line.text)
        if line.done == true { return .result(dialog: "\(name) is already done.") }
        guard Pinned.change(note.path, line: line.number, line.raw) else { throw TodoList.Problem.gone }
        TodoList.push(note.path)
        return .result(dialog: "Marked \(name) as done.")
    }
}

struct RemoveTodo: AppIntent {
    static var title: LocalizedStringResource = "Remove To-Do"
    static var description = IntentDescription("Deletes an item from the note that the Markdowner widget shows.")
    static var parameterSummary: some ParameterSummary { Summary("Remove \(\.$item) from the to-do list") }
    @Parameter(title: "Item", requestValueDialog: "Which item?") var item: TodoEntity

    func perform() async throws -> some ProvidesDialog {
        let note = try TodoList.note()
        let line = try TodoList.line(item, in: note.path)
        let name = TodoList.plain(line.text)
        // The delete cannot be undone from Siri, so the user says yes first. A "no" throws and ends the intent.
        try await requestConfirmation(result: .result(dialog: "Remove \(name) from \(note.name)?"))
        guard Pinned.change(note.path, line: line.number, line.raw, kind: "remove") else { throw TodoList.Problem.gone }
        TodoList.push(note.path)
        return .result(dialog: "Removed \(name).")
    }
}

/// The sentences for Siri. They are a contract: add new ones, do not change or remove one after a release.
struct TodoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ReadTodos(), phrases: [
            "What's on my \(.applicationName) list",
            "What's on my to-do list in \(.applicationName)",
            "Read my \(.applicationName) list",
        ], shortTitle: "Read To-Do List", systemImageName: "list.bullet")
        AppShortcut(intent: AddTodo(), phrases: [
            "Add to my \(.applicationName) list",
            "Add to my to-do list in \(.applicationName)",
            "Add a to-do in \(.applicationName)",
        ], shortTitle: "Add To-Do", systemImageName: "plus.circle")
        AppShortcut(intent: MarkTodo(), phrases: [
            "Mark \(\.$item) on my \(.applicationName) list",
            "Mark \(\.$item) as done in \(.applicationName)",
            "Mark an item on my \(.applicationName) list",
        ], shortTitle: "Mark as Done", systemImageName: "checkmark.circle")
        AppShortcut(intent: RemoveTodo(), phrases: [
            "Remove \(\.$item) from my \(.applicationName) list",
            "Delete \(\.$item) from my \(.applicationName) list",
            "Remove an item from my \(.applicationName) list",
        ], shortTitle: "Remove To-Do", systemImageName: "minus.circle")
    }
}
