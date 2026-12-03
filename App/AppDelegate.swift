import UIKit
import UniformTypeIdentifiers

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let browser = BrowserController()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        window = UIWindow(windowScene: scene)
        window?.rootViewController = browser
        window?.overrideUserInterfaceStyle = Settings.appearance
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.window?.overrideUserInterfaceStyle = Settings.appearance
        }
        window?.makeKeyAndVisible()
        if let url = options.urlContexts.first?.url { browser.open(url) }
        #if DEBUG
        // For screenshots and tests: -openPath /path/to/file.md
        if let path = UserDefaults.standard.string(forKey: "openPath") { browser.open(URL(fileURLWithPath: path)) }
        #endif
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        if let url = contexts.first?.url { browser.open(url) }
    }
}

/// The notes folder the user picked. Gives access to images next to the notes.
enum NotesFolder {
    private static let key = "notesFolder"

    static func restore() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else { return nil } // access stays open while the app runs
        if stale { save(url) }
        return url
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

    /// First start: explain the notes folder one time.
    private func welcome() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: "welcomed"), d.data(forKey: "notesFolder") == nil, d.string(forKey: "openPath") == nil, presentedViewController == nil else { return }
        let alert = UIAlertController(title: "Welcome to Markdowner", message: "Choose the folder that holds your notes. Then pictures next to a note and links to other notes work. You can change the folder later in Settings.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Choose Folder…", style: .default) { [weak self] _ in
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
            picker.delegate = self
            self?.present(picker, animated: true)
        })
        alert.addAction(UIAlertAction(title: "Not Now", style: .cancel))
        // A moment later: the file browser is not ready for an alert when it first shows.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, self.presentedViewController == nil, self.view.window != nil else { return }
            self.present(alert, animated: true) { d.set(true, forKey: "welcomed") }
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        UserDefaults.standard.set(url.lastPathComponent, forKey: "notesFolderName")
        DispatchQueue.global(qos: .utility).async { NotesFolder.save(url) }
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
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Untitled.md")
        do { try Data().write(to: url); importHandler(url, .move) } catch { importHandler(nil, .none) }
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
