import UIKit
import UniformTypeIdentifiers

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let browser = BrowserController()
    private var sidebar = Settings.sidebar ? SidebarController() : nil // `applySidebar` changes it

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        window = UIWindow(windowScene: scene)
        window?.rootViewController = sidebar ?? browser
        window?.overrideUserInterfaceStyle = Look.style
        window?.tintColor = Look.color(.accent)
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Look.reload()
            self?.window?.overrideUserInterfaceStyle = Look.style
            self?.window?.tintColor = Look.color(.accent)
            Look.paintMacWindows()
            self?.shareLook()
        }
        NotificationCenter.default.addObserver(forName: Settings.closed, object: nil, queue: .main) { [weak self] _ in self?.applySidebar() }
        window?.makeKeyAndVisible()
        if let url = options.urlContexts.first?.url { open(url) }
        // The note that was open when the app stopped opens again. Off the main thread, as in `open`.
        else if let last = UserDefaults.standard.string(forKey: "lastNote"), UserDefaults.standard.string(forKey: "openPath") == nil {
            Pinned.queue.async {
                guard let note = Pinned.url(last), FileManager.default.fileExists(atPath: note.path) || (try? note.checkResourceIsReachable()) == true else { return }
                DispatchQueue.main.async { if self.sidebar?.shown == nil, self.browser.shown == nil { self.show(note) } }
            }
        }
        #if DEBUG
        // For screenshots and tests: -openPath /path/to/file.md
        if let path = UserDefaults.standard.string(forKey: "openPath") { show(URL(fileURLWithPath: path)) }
        #endif
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        if let url = contexts.first?.url { open(url) }
    }

    /// The Sidebar switch of Settings, when the Settings sheet closes: the open note saves, the main screen changes, the note opens again.
    private func applySidebar() {
        guard Settings.sidebar != (sidebar != nil), let window else { return }
        let editor = sidebar?.shown ?? browser.shown?.navigationController?.viewControllers.last as? EditorViewController
        // Not while a different sheet is up (the welcome guide, an alert): the next time Settings closes does it.
        var top = window.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        guard top === window.rootViewController || (editor != nil && top === editor?.navigationController) else { return }
        let swap = {
            self.browser.dismiss(animated: false) // the note that the file browser shows
            self.sidebar = Settings.sidebar ? SidebarController() : nil
            window.rootViewController = self.sidebar ?? self.browser
            if let note = editor?.url { DispatchQueue.main.async { self.show(note) } }
        }
        if let editor { editor.onLeave = swap; editor.close() } else { swap() }
    }

    private func show(_ url: URL) {
        if let sidebar { sidebar.open(url) } else { browser.open(url) }
    }

    /// A file, or `markdowner://pinned` from the widget: the note that the widget shows.
    func open(_ url: URL) {
        guard url.scheme == "markdowner" else { return show(url) }
        // Off the main thread: a bookmark to a network drive can wait a long time for the drive.
        let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "path" }?.value
        Pinned.queue.async {
            guard let path = path ?? Pinned.note(nil)?.path, let note = Pinned.url(path) else { return }
            DispatchQueue.main.async { if (self.sidebar?.shown ?? self.browser.shown as? EditorViewController)?.url.standardizedFileURL.path != note.standardizedFileURL.path { self.show(note) } }
        }
    }

    /// The widget draws with the colors and the font of the app. Apple's colors when the theme is System.
    private func shareLook() {
        Pinned.look = ["colors": Look.name.isEmpty ? [] : Look.colors.map { Look.hex($0, dark: false) },
                       "font": UserDefaults.standard.integer(forKey: "font"), "family": Settings.fontFamily]
    }

    /// Ticks from the widget go into the file. Then an open note reads the file again.
    func sceneDidBecomeActive(_ scene: UIScene) {
        Pinned.store.set(Settings.linkedTodos, forKey: "linked")
        Pinned.store.set(Settings.sinkTodos, forKey: "sink")
        Look.paintMacWindows()
        shareLook()
        DispatchQueue.global(qos: .utility).async {
            if Pinned.sync(Pinned.due, wait: 10) { DispatchQueue.main.async { NotificationCenter.default.post(name: Pinned.changed, object: nil) } }
            TodoShortcuts.updateAppShortcutParameters() // Siri learns the item names of the list
        }
    }
}

/// Where the app runs. All code that is different on a Mac asks here, so a search for `Platform.isMac` finds every difference.
enum Platform {
    /// The iPad app on a Mac with an Apple chip ("Designed for iPad").
    static let isMac = ProcessInfo.processInfo.isiOSAppOnMac
    /// An iPhone: the sidebar is off by default, and it is a drawer on top of the note (`SidebarController`).
    static let isPhone = UIDevice.current.userInterfaceIdiom == .phone
}

/// The notes folder the user picked. Gives access to images next to the notes.
enum NotesFolder {
    private static let key = "notesFolder"

    static func restore() -> URL? {
        #if DEBUG
        // For screenshots of the sidebar: -notesPath /folder
        if let path = UserDefaults.standard.string(forKey: "notesPath") { return URL(fileURLWithPath: path) }
        #endif
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else { return nil } // access stays open while the app runs
        if stale { save(url) }
        return url
    }

    /// The name the user typed, as a file name. "/" and ":" cannot be in a file name. An empty name becomes Untitled.
    static func fileName(_ typed: String, ext: String?) -> String {
        var name = typed.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        while name.hasPrefix(".") { name.removeFirst() }
        if name.isEmpty { name = "Untitled" }
        if let ext, !ext.isEmpty, !name.lowercased().hasSuffix("." + ext.lowercased()) { name += "." + ext }
        return name
    }

    static func save(_ url: URL) {
        _ = url.startAccessingSecurityScopedResource()
        UserDefaults.standard.set(try? url.bookmarkData(), forKey: key)
    }
}

/// Home screen: the Apple file browser.
final class BrowserController: UIDocumentBrowserViewController, UIDocumentBrowserViewControllerDelegate, UIDocumentPickerDelegate {
    private var revealed = false

    init() {
        super.init(forOpening: [UTType("net.daringfireball.markdown") ?? .plainText, .plainText])
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        allowsDocumentCreation = true
        allowsPickingMultipleItems = false
        let settings = UIBarButtonItem(image: UIImage(systemName: "gearshape"), primaryAction: UIAction { [weak self] _ in
            if let self { Settings.present(from: self) }
        })
        settings.accessibilityLabel = "Settings"
        additionalTrailingNavigationBarButtonItems = [settings]
        // On a Mac the browser is a separate open window. After Cancel the app window is empty, so it gets its own buttons.
        guard Platform.isMac else { return }
        var open = UIButton.Configuration.filled(); open.title = "Open Note…"
        var gear = UIButton.Configuration.plain(); gear.title = "Settings"
        let stack = UIStackView(arrangedSubviews: [
            UIButton(configuration: open, primaryAction: UIAction { [weak self] _ in
                let picker = UIDocumentPickerViewController(forOpeningContentTypes: [UTType("net.daringfireball.markdown") ?? .plainText, .plainText])
                picker.delegate = self
                self?.present(picker, animated: true)
            }),
            UIButton(configuration: gear, primaryAction: UIAction { [weak self] _ in if let self { Settings.present(from: self) } }),
        ])
        stack.axis = .vertical
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([stack.centerXAnchor.constraint(equalTo: view.centerXAnchor), stack.centerYAnchor.constraint(equalTo: view.centerYAnchor)])
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let url = urls.first { open(url) }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !revealed else { return }
        revealed = true
        // Off the main thread: a bookmark to a network drive can wait a long time for the drive.
        // No jump to the folder here: the browser already opens at the last place.
        DispatchQueue.global(qos: .utility).async {
            NSLog("MDFILE notes folder: %@", NotesFolder.restore()?.path ?? "none")
        }
        welcome()
    }

    /// First start: the welcome guide.
    private func welcome() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: Onboarding.seenKey), d.string(forKey: "openPath") == nil else { return }
        // A moment later: the file browser is not ready to present when it first shows.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, self.presentedViewController == nil, self.view.window != nil else { return }
            Onboarding.present(from: self)
        }
    }

    /// The note on screen, if there is one.
    var shown: UIViewController? {
        var top: UIViewController = self, nav: UINavigationController?
        while let next = top.presentedViewController { top = next; nav = next as? UINavigationController ?? nav }
        return nav?.viewControllers.first
    }

    func open(_ url: URL) {
        let nav = UINavigationController(rootViewController: EditorViewController(url: url))
        nav.modalPresentationStyle = .fullScreen
        // The note comes in from the right, like a pushed screen. Then "back" and the swipe from the left edge make sense.
        view.window?.layer.add(Slide.from(.fromRight), forKey: nil)
        (presentedViewController ?? self).present(nav, animated: false)
    }

    func documentBrowser(_ controller: UIDocumentBrowserViewController, didPickDocumentsAt documentURLs: [URL]) {
        if let url = documentURLs.first { open(url) }
    }

    func documentBrowser(_ controller: UIDocumentBrowserViewController, didRequestDocumentCreationWithHandler importHandler: @escaping (URL?, UIDocumentBrowserViewController.ImportMode) -> Void) {
        let alert = UIAlertController(title: "New Note", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "Untitled"; $0.autocapitalizationType = .sentences; $0.clearButtonMode = .whileEditing }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in importHandler(nil, .none) })
        let create = UIAlertAction(title: "Create", style: .default) { _ in
            let name = NotesFolder.fileName(alert.textFields?.first?.text ?? "", ext: "md")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
            do { try Data().write(to: url); importHandler(url, .move) } catch { importHandler(nil, .none) }
        }
        alert.addAction(create)
        alert.preferredAction = create
        controller.present(alert, animated: true)
    }

    func documentBrowser(_ controller: UIDocumentBrowserViewController, didImportDocumentAt sourceURL: URL, toDestinationURL destinationURL: URL) {
        open(destinationURL)
    }
}

enum Slide {
    static func from(_ side: CATransitionSubtype) -> CATransition {
        let t = CATransition()
        t.type = .push
        t.subtype = side
        t.duration = 0.3
        t.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        return t
    }
}
