import Foundation

/// One markdown file on disk. Knows the text it last read or wrote (`synced`), so it can tell
/// when another device changed the file. Works without version history (network drives).
/// All calls block. Call them off the main thread.
final class NoteFile {
    enum Change: Equatable { case none, reload(String), conflict(String) }
    enum SaveResult: Equatable { case saved, conflict(String) }

    let url: URL
    private(set) var synced = ""
    private let scoped: Bool

    init(url: URL) {
        self.url = url
        scoped = url.startAccessingSecurityScopedResource()
    }
    deinit { if scoped { url.stopAccessingSecurityScopedResource() } }

    func load() throws -> String {
        synced = try read()
        return synced
    }

    /// Compares the disk with the last synced text and with the text in the editor.
    func check(current: String) throws -> Change {
        let disk = try read()
        if disk == synced { return .none }
        if current == synced || current == disk { synced = disk; return .reload(disk) }
        return .conflict(disk)
    }

    /// Writes only if nobody else changed the file since the last sync.
    func save(_ text: String) throws -> SaveResult {
        if text == synced { return .saved }
        let disk = try read()
        if disk != synced && disk != text { return .conflict(disk) }
        try write(text)
        return .saved
    }

    /// Conflict answer "keep this version".
    func overwrite(with text: String) throws { try write(text) }

    /// Conflict answer "keep other version".
    func accept(_ disk: String) { synced = disk }

    /// Conflict answer "keep both": stores the other version next to the file.
    @discardableResult
    func writeCopy(of other: String, date: Date = Date()) throws -> URL {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HHmmss"
        let name = url.deletingPathExtension().lastPathComponent + " (conflict \(f.string(from: date)))." + url.pathExtension
        let copy = url.deletingLastPathComponent().appendingPathComponent(name)
        try Data(other.utf8).write(to: copy)
        return copy
    }

    private func read() throws -> String {
        var result: Result<String, Error> = .failure(CocoaError(.fileReadUnknown))
        var coordError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { u in
            result = Result {
                guard let s = String(data: try Data(contentsOf: u), encoding: .utf8) else { throw CocoaError(.fileReadInapplicableStringEncoding) }
                return s
            }
        }
        if let coordError { throw coordError }
        return try result.get()
    }

    private func write(_ text: String) throws {
        var result: Result<Void, Error> = .failure(CocoaError(.fileWriteUnknown))
        var coordError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordError) { u in
            // ponytail: in-place write, not atomic. Atomic writes need folder access and leave
            // temp folders on network drives. Switch to atomic if partial writes ever happen.
            result = Result { try Data(text.utf8).write(to: u) }
        }
        if let coordError { throw coordError }
        try result.get()
        synced = text
    }
}
