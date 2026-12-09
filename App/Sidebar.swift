import SwiftUI
import QuickLook
import UniformTypeIdentifiers

/// iPad and Mac: the notes folder as a list next to the note (model: Apple Notes).
/// Experiment (2026-12-07). Settings toggle "Sidebar", default off. It takes the place of the file browser.
final class SidebarController: UISplitViewController, QLPreviewControllerDataSource {
    private var previewURL: URL?
    private var pending: (() -> Void)?
    private let model = SidebarModel()
    private let empty = UIViewController()
    private var opened = false

    init() {
        super.init(style: .doubleColumn)
        preferredDisplayMode = .oneBesideSecondary
        if Platform.isPhone {
            // An iPhone is narrow, so a split view becomes one stack with no way to close the list.
            // With a regular width it stays a split view, and the list is a drawer on top of the note (the owner, 2026-12-07).
            traitOverrides.horizontalSizeClass = .regular
            preferredSplitBehavior = .overlay
        }
        model.guarded = { [weak self] in self?.guarded($0, $1) }
        model.preview = { [weak self] in self?.preview($0) }
        let list = SidebarView(model: model, open: { [weak self] in self?.open($0) })
        setViewController(UIHostingController(rootView: list), for: .primary)
        paint()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.paint() }
        var text = UIContentUnavailableConfiguration.empty()
        text.text = "No Note"
        text.secondaryText = "Choose a note in the list."
        empty.contentUnavailableConfiguration = text
        // Settings is in the header of a note. With no note open, the empty page has the button.
        let gear = UIBarButtonItem(image: UIImage(systemName: "gearshape"), primaryAction: UIAction { [weak self] _ in if let self { Settings.present(from: self) } })
        gear.accessibilityLabel = "Settings"
        empty.navigationItem.rightBarButtonItem = gear
        setViewController(empty, for: .secondary)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// The list, its top bar and the empty page get the theme background.
    private func paint() {
        Look.reload()
        let list = viewController(for: .primary)
        list?.view.backgroundColor = Look.name.isEmpty ? .systemBackground : Look.sidebar
        Look.paint(list?.navigationController?.navigationBar, Look.sidebar)
        empty.view.backgroundColor = Look.color(.background)
        Look.paint(empty.navigationController?.navigationBar)
    }

    /// Option-Command-S shows and hides the list. The user can change the keys (`Shortcut.all`).
    override var keyCommands: [UIKeyCommand]? {
        Shortcut.current.filter { $0.command == .sidebar }.map { $0.keyCommand(#selector(toggleList)) }
    }
    @objc func toggleList() {
        if displayMode == .secondaryOnly { show(.primary) } else { hide(.primary) }
    }

    /// First start: the welcome guide (the file browser does the same in `BrowserController.welcome`).
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        let d = UserDefaults.standard
        if !d.bool(forKey: Onboarding.seenKey), d.string(forKey: "openPath") == nil, presentedViewController == nil { Onboarding.present(from: self) }
        // iPhone: with no note to show, the first screen is the list.
        if Platform.isPhone, !opened, shown == nil, d.string(forKey: "lastNote") == nil, d.string(forKey: "openPath") == nil { show(.primary) }
        opened = true
    }

    /// The notes on screen: the note from the list, and on top of it the notes opened from links.
    private var editors: [EditorViewController] {
        let second = viewController(for: .secondary)
        return (second as? UINavigationController ?? second?.navigationController)?.viewControllers.compactMap { $0 as? EditorViewController } ?? []
    }
    var shown: EditorViewController? { editors.last }

    /// The note on screen saves first. It calls `proceed` when its text is safe (`EditorViewController.leave`).
    private func after(_ work: @escaping () -> Void) {
        pending = work
        if let shown { shown.close() } else { proceed() }
    }

    func open(_ url: URL) {
        after {
            self.setViewController(UINavigationController(rootViewController: EditorViewController(url: url)), for: .secondary)
            self.show(.secondary)
            if Platform.isPhone { self.hide(.primary) }
        }
    }

    /// A picture of the list in Apple's viewer, as a picture of a note (`host.onPreview` in `EditorViewController`).
    private func preview(_ url: URL) {
        previewURL = url
        let viewer = QLPreviewController()
        viewer.dataSource = self
        // In a navigation controller: alone, the viewer starts with a black background and no buttons.
        viewer.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        present(UINavigationController(rootViewController: viewer), animated: true)
    }
    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { previewURL == nil ? 0 : 1 }
    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { previewURL! as NSURL }

    @discardableResult func proceed() -> Bool {
        guard let work = pending else { return false }
        pending = nil
        work()
        return true
    }

    /// A rename moves the file. An open note would write to the old place again.
    /// So a note that the change touches saves and closes first. `work(true)`: a note was closed.
    private func guarded(_ url: URL, _ work: @escaping (Bool) -> Void) {
        let path = url.standardizedFileURL.path + "/"
        guard editors.contains(where: { ($0.url.standardizedFileURL.path + "/").hasPrefix(path) }) else { return work(false) }
        after {
            self.setViewController(self.empty, for: .secondary)
            work(true)
        }
    }
}

/// One line of the list.
struct Entry: Hashable, Identifiable {
    let url: URL
    let dir: Bool
    var cloud = false // in iCloud, not on this device yet
    var readable = true
    /// A file the app can open (`types`). All other files show gray: no tap, but the menu works (the owner, 2026-12-07).
    let note: Bool
    /// A picture file: a tap shows it in Apple's viewer (the owner, 2026-12-09).
    let picture: Bool
    var openable: Bool { (note || picture) && readable }
    var id: URL { url }
    static let types = ["md", "markdown", "txt"]
    /// The name in the list: with the extension (the owner, 2026-12-07).
    var name: String { url.lastPathComponent }
    /// The name for the search: no extension. If not, "md" finds each note.
    var stem: String { dir ? name : url.deletingPathExtension().lastPathComponent }

    init(_ url: URL) {
        let v = try? url.resourceValues(forKeys: [.isDirectoryKey, .isReadableKey, .ubiquitousItemDownloadingStatusKey])
        dir = v?.isDirectory ?? url.hasDirectoryPath
        note = !dir && Entry.types.contains(url.pathExtension.lowercased())
        picture = !dir && UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
        self.url = url
        cloud = v?.ubiquitousItemDownloadingStatus == .notDownloaded
        readable = v?.isReadable ?? true
    }
}

@Observable final class SidebarModel {
    var stamp = 0 // goes up after each change on disk: the lists read again
    var selected: URL?
    var preview: (URL) -> Void = { _ in } // shows a picture in Apple's viewer (`SidebarController.preview`)
    var prompt: String? // the title of the name question, while it shows
    var name = ""
    @ObservationIgnored var answer: (String) -> Void = { _ in } // stays after the question closes: the OK button reads it then
    var error: String?
    var deleting: Entry? // the item of the delete question, while it shows
    var guarded: (URL, @escaping (Bool) -> Void) -> Void = { $1(false) }

    private func ask(_ title: String, _ start: String, _ action: @escaping (String) -> Void) {
        name = start
        answer = action
        prompt = title
    }

    // ponytail: plain FileManager calls, no file coordinator. Add it when iCloud shows a stale list after a change.
    private func run(_ work: @escaping () throws -> Void, then: @escaping () -> Void = {}) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try work() }
            DispatchQueue.main.async {
                self.stamp += 1
                if case .failure(let e) = result { self.error = e.localizedDescription } else { then() }
            }
        }
    }

    func create(in folder: URL, dir: Bool) {
        ask(dir ? "New Folder" : "New Note", "") { name in
            let url = folder.appendingPathComponent(NotesFolder.fileName(name, ext: dir ? nil : "md"), isDirectory: dir)
            self.run {
                // The app never writes over a file.
                if dir { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false) }
                else { try Data().write(to: url, options: .withoutOverwriting) }
            } then: { if !dir { self.selected = url } }
        }
    }

    func rename(_ entry: Entry) {
        ask("Rename", entry.name) { name in
            // The user can type a new extension (.md, .markdown, .txt). A name with no such extension keeps the old one.
            let typed = Entry.types.contains((name as NSString).pathExtension.lowercased())
            let new = entry.url.deletingLastPathComponent()
                .appendingPathComponent(NotesFolder.fileName(name, ext: entry.dir || typed ? nil : entry.url.pathExtension), isDirectory: entry.dir)
            guard new.lastPathComponent != entry.url.lastPathComponent else { return }
            self.guarded(entry.url) { wasOpen in
                self.selected = nil
                self.run { try FileManager.default.moveItem(at: entry.url, to: new) } // fails when the name is taken
                    then: { if wasOpen, !entry.dir { self.selected = new } }
            }
        }
    }

    /// An open note in it saves and closes first. To the trash when the place has one (iCloud Drive, On My iPhone, Mac); if not, the item is removed.
    func delete(_ entry: Entry) {
        guarded(entry.url) { wasOpen in
            if wasOpen { self.selected = nil }
            self.run {
                do { try FileManager.default.trashItem(at: entry.url, resultingItemURL: nil) }
                catch { try FileManager.default.removeItem(at: entry.url) }
            }
        }
    }
}

/// The notes and folders in a folder. `problem` is the error text when the app cannot read the folder.
private func notes(in folder: URL) async -> (entries: [Entry], problem: String?) {
    // Off the main thread: a network drive can be slow.
    await Task.detached {
        #if DEBUG
        Thread.sleep(forTimeInterval: UserDefaults.standard.double(forKey: "slowFolder")) // `-slowFolder 3` acts as a slow network drive
        #endif
        // Through the file coordinator: a folder of the Files app (network drive, iCloud Drive) loads its contents when the app asks this way.
        // A plain read gave an empty list for a folder on a network drive on the owner's iPhone (2026-12-07).
        var result: Result<[URL], Error> = .success([])
        var failed: NSError?
        NSFileCoordinator().coordinate(readingItemAt: folder, options: [], error: &failed) { url in
            result = Result { try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey, .isReadableKey, .ubiquitousItemDownloadingStatusKey], options: .skipsHiddenFiles) }
        }
        if let failed { result = .failure(failed) }
        switch result {
        case .failure(let error): return ([], error.localizedDescription)
        case .success(let all):
            return (all.map(Entry.init).sorted {
                $0.dir != $1.dir ? $0.dir : $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending
            }, nil)
        }
    }.value
}

// MARK: - Search

private struct Doc { let entry: Entry; let folder: String; let text: String }
private struct Hit: Identifiable { let entry: Entry; let folder: String; let line: String; var id: URL { entry.url } }

/// All notes and folders below the notes folder, with the note text.
// ponytail: the whole text sits in memory and each search reads all of it. Stops at 5000 items, 1 MB a note.
// Notes in iCloud that are not on the device have no text here. Make a real index when a folder is too large for this.
private func index(_ root: URL) async -> [Doc] {
    await Task.detached {
        var docs: [Doc] = []
        let keys: [URLResourceKey] = [.isDirectoryKey, .isReadableKey, .ubiquitousItemDownloadingStatusKey, .fileSizeKey]
        let all = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants])
        while let url = all?.nextObject() as? URL, docs.count < 5000, !Task.isCancelled {
            let entry = Entry(url)
            guard entry.dir || entry.note else { continue } // the search has notes and folders only
            let small = ((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) <= 1_000_000
            let text = entry.dir || entry.cloud || !small ? "" : (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            let folder = url.deletingLastPathComponent().standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count).drop { $0 == "/" }
            docs.append(Doc(entry: entry, folder: String(folder), text: text))
        }
        return docs
    }.value
}

/// Names first (fuzzy), then notes whose text has all the words.
private func find(_ query: String, in docs: [Doc]) async -> [Hit] {
    await Task.detached {
        let fold: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let words = query.split(separator: " ").map(String.init)
        var hits: [(Int, Hit)] = []
        for d in docs {
            if Task.isCancelled { return [] }
            if let score = EditorCommands.fuzzy(query, in: d.entry.stem) {
                hits.append((score, Hit(entry: d.entry, folder: d.folder, line: "")))
            } else if let first = words.first, let r = d.text.range(of: first, options: fold),
                      words.dropFirst().allSatisfy({ d.text.range(of: $0, options: fold) != nil }) {
                let line = d.text[d.text.lineRange(for: r)].trimmingCharacters(in: .whitespacesAndNewlines)
                hits.append((10_000, Hit(entry: d.entry, folder: d.folder, line: String(line.prefix(140)))))
            }
        }
        return hits.sorted { $0.0 < $1.0 }.prefix(50).map(\.1)
    }.value
}

// MARK: - Views

private struct SidebarView: View {
    @Bindable var model: SidebarModel
    let open: (URL) -> Void
    @AppStorage("notesFolderName") private var name = ""
    @State private var root: URL?
    @State private var items: [Entry] = []
    @State private var picking = false
    @State private var pickNote = false // the picker asks for one note, not for the notes folder
    @State private var problem: String?
    @State private var query = ""
    @State private var docs: [Doc]?
    @State private var hits: [Hit] = []
    @State private var loaded = false // false until the first read of the notes folder is done

    private func load() async {
        if root == nil { root = await Task.detached { NotesFolder.restore() }.value }
        if let root { (items, problem) = await notes(in: root) }
        if !Task.isCancelled { loaded = true }
        docs = nil // the search reads the folder again
    }

    private func search() async {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard let root, !words.isEmpty else { hits = []; return }
        try? await Task.sleep(for: .milliseconds(200)) // wait for the end of the typing
        if Task.isCancelled { return }
        if docs == nil { docs = await index(root) }
        let found = await find(words, in: docs ?? [])
        if !Task.isCancelled { hits = found }
    }

    var body: some View {
        List(selection: $model.selected) {
            // A network drive can need some seconds: without this the list looks empty or frozen.
            if !loaded { Loading() }
            else if root == nil {
                Button("Choose Notes Folder…") { pickNote = false; picking = true }
                Button("Open Note…") { pickNote = true; picking = true }
            }
            // The app cannot read the folder (a network drive that is not connected, for example).
            if let problem {
                Text("Cannot read the notes folder. \(problem)").font(.callout).foregroundStyle(.secondary).selectionDisabled()
                Button("Try Again") { model.stamp += 1 }
            } else if loaded, root != nil, items.isEmpty, query.isEmpty {
                // iOS gives apps an empty list for a folder on some network drives, with no error (see AGENTS.md). The Files browser can show it.
                Text(root?.path.contains("/LiveFiles/") == true
                     ? "iOS shows no files in this network drive folder. This is a known problem of iOS with some network drives. To open your notes, turn off Sidebar in Settings."
                     : "No notes in this folder.").font(.callout).foregroundStyle(.secondary).selectionDisabled()
            }
            if query.trimmingCharacters(in: .whitespaces).isEmpty { Rows(entries: items, model: model) }
            else {
                ForEach(hits) { hit in
                    if hit.entry.dir { FolderRow(entry: hit.entry, model: model) }
                    else { NoteRow(entry: hit.entry, model: model, folder: hit.folder, line: hit.line) }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden) // `SidebarController.paint` gives the color
        .modifier(SearchField(text: $query))
        .navigationTitle(root?.lastPathComponent ?? "Notes")
        .toolbar {
            ToolbarItem {
                Menu("Add", systemImage: "plus") {
                    if let root {
                        Button("New Note", systemImage: "square.and.pencil") { model.create(in: root, dir: false) }
                        Button("New Folder", systemImage: "folder.badge.plus") { model.create(in: root, dir: true) }
                        Divider()
                    }
                    // One note from any place, for a user who cannot give the app a whole folder.
                    Button("Open Note…", systemImage: "doc") { pickNote = true; picking = true }
                    Button("Choose Notes Folder…", systemImage: "folder") { pickNote = false; picking = true }
                }
            }
        }
        .onChange(of: model.selected) { _, url in if let url { open(url) } }
        .task(id: model.stamp) { await load() }
        .task(id: "\(query) \(model.stamp)") { await search() }
        // The lists read again each time the app comes to the front.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in model.stamp += 1 }
        .fileImporter(isPresented: $picking, allowedContentTypes: pickNote ? [UTType("net.daringfireball.markdown") ?? .plainText, .plainText] : [.folder]) { result in
            guard case .success(let url) = result else { return }
            if pickNote {
                _ = url.startAccessingSecurityScopedResource() // access stays open while the app runs
                model.selected = url
                return
            }
            name = url.lastPathComponent
            Task {
                await Task.detached { NotesFolder.save(url) }.value
                root = url
                items = []
                loaded = false
                model.stamp += 1
            }
        }
        .alert(model.prompt ?? "", isPresented: Binding(get: { model.prompt != nil }, set: { if !$0 { model.prompt = nil } })) {
            TextField("Name", text: $model.name)
            Button("Cancel", role: .cancel) {}
            Button("OK") { model.answer(model.name) }
        }
        .alert("That Did Not Work", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(model.error ?? "") }
        .alert("Delete “\(model.deleting?.name ?? "")”?", isPresented: Binding(get: { model.deleting != nil }, set: { if !$0 { model.deleting = nil } }), presenting: model.deleting) { entry in
            Button("Delete", role: .destructive) { model.delete(entry) }
            Button("Cancel", role: .cancel) {}
        } message: { entry in Text(entry.dir ? "All files in the folder go too. You cannot undo this in Markdowner." : "You cannot undo this in Markdowner.") }
    }
}

/// The menu items for a file or a folder on disk. The Mac shows it in the Finder, the other devices in the Files app.
private struct FileActions: View {
    let entry: Entry
    let model: SidebarModel

    var body: some View {
        Button(Platform.isMac ? "Show in Finder" : "Show in Files", systemImage: "folder") { reveal() }
        Button("Delete", systemImage: "trash", role: .destructive) { model.deleting = entry }
    }

    private func reveal() {
        if Platform.isMac {
            // ponytail: an iPad app on a Mac has no API for the Finder, so this goes to AppKit through the runtime (as `Look.paintMacWindows`).
            let finder = (NSClassFromString("NSWorkspace") as? NSObject.Type)?.value(forKey: "sharedWorkspace") as? NSObject
            _ = finder?.perform(NSSelectorFromString("activateFileViewerSelectingURLs:"), with: [entry.url])
        } else if var parts = URLComponents(url: entry.url, resolvingAgainstBaseURL: false) {
            parts.scheme = "shareddocuments" // the Files app
            if let url = parts.url { UIApplication.shared.open(url) }
        }
    }
}

/// The search field. The one place where the sidebar is not the same on the iPad and on the Mac.
/// A new difference between the two gets its own type like this one, with `Platform.isMac` inside. Keep `SidebarView` free of it.
private struct SearchField: ViewModifier {
    @Binding var text: String

    func body(content: Content) -> some View {
        // Mac: Apple's search controller crashes when the iPad app runs on a Mac
        // (`_screenBasedFocusUnsupported` in `_UISearchPresentationController`, macOS 26.7, 2026-12-07).
        if Platform.isMac { content.safeAreaInset(edge: .top) { plain } }
        else { content.searchable(text: $text, placement: .sidebar, prompt: "Search") }
    }

    private var plain: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search", text: $text).autocorrectionDisabled().textInputAutocapitalization(.never)
            if !text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { text = "" }.labelStyle(.iconOnly).foregroundStyle(.secondary).buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background(.quaternary, in: Capsule())
        .padding(.horizontal, 16).padding(.bottom, 6)
    }
}

/// The row that shows while a folder loads.
private struct Loading: View {
    var body: some View {
        HStack(spacing: 8) { ProgressView().id(UUID()); Text("Loading…").foregroundStyle(.secondary) } // a new id: a spinner in a list row stops after the row is used again
            .selectionDisabled()
    }
}

private struct Rows: View {
    let entries: [Entry]
    let model: SidebarModel
    var body: some View {
        ForEach(entries) { entry in
            if entry.dir { FolderRow(entry: entry, model: model) } else { NoteRow(entry: entry, model: model) }
        }
    }
}

private struct NoteRow: View {
    let entry: Entry
    let model: SidebarModel
    var folder = ""
    var line = ""

    var body: some View {
        HStack {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                    if !line.isEmpty { Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                    if !folder.isEmpty { Text(folder).font(.caption2).foregroundStyle(.tertiary).lineLimit(1) }
                }
            } icon: { Image(systemName: entry.note ? "doc.text" : entry.picture ? "photo" : "doc") }
            Spacer()
            // Not on this device yet: the note loads from iCloud when the user opens it.
            if entry.cloud { Image(systemName: "icloud.and.arrow.down").foregroundStyle(.secondary).accessibilityLabel("In iCloud") }
        }
        .opacity(entry.openable ? (entry.cloud ? 0.6 : 1) : 0.35)
        .tag(entry.url)
        .selectionDisabled(!entry.openable || entry.picture) // the app cannot open it: no tap. A picture is not a note: its tap is below.
        .contentShape(Rectangle())
        .gesture(entry.picture && entry.openable ? TapGesture().onEnded { model.preview(entry.url) } : nil) // nil: a note keeps the tap of the list
        .contextMenu {
            if entry.picture, entry.openable { Button("View", systemImage: "eye") { model.preview(entry.url) } }
            // New items go next to this note.
            Button("New Note", systemImage: "square.and.pencil") { model.create(in: entry.url.deletingLastPathComponent(), dir: false) }
            Button("New Folder", systemImage: "folder.badge.plus") { model.create(in: entry.url.deletingLastPathComponent(), dir: true) }
            Button("Rename", systemImage: "pencil") { model.rename(entry) }
            FileActions(entry: entry, model: model)
        }
    }
}

/// A folder reads its contents when the user opens it.
private struct FolderRow: View {
    let entry: Entry
    let model: SidebarModel
    @State private var open = false
    @State private var items: [Entry] = []
    @State private var loaded = false

    var body: some View {
        DisclosureGroup(isExpanded: $open) { if loaded { Rows(entries: items, model: model) } else { Loading() } } label: {
            Label(entry.name, systemImage: "folder")
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { withAnimation { open.toggle() } }
                .contextMenu {
                    Button("New Note", systemImage: "square.and.pencil") { open = true; model.create(in: entry.url, dir: false) }
                    Button("New Folder", systemImage: "folder.badge.plus") { open = true; model.create(in: entry.url, dir: true) }
                    Button("Rename", systemImage: "pencil") { model.rename(entry) }
                    FileActions(entry: entry, model: model)
                }
        }
        .selectionDisabled() // a folder is not a note: a tap only opens and closes it
        .task(id: "\(open) \(model.stamp)") { if open { items = await notes(in: entry.url).entries; if !Task.isCancelled { loaded = true } } }
    }
}
