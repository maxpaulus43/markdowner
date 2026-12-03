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
        let folder = UIBarButtonItem(image: UIImage(systemName: "folder.badge.gearshape"), primaryAction: UIAction { [weak self] _ in
            let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
            picker.delegate = self
            self?.present(picker, animated: true)
        })
        folder.accessibilityLabel = "Choose notes folder"
        additionalTrailingNavigationBarButtonItems = [folder]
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
    }

    func open(_ url: URL) {
        let nav = UINavigationController(rootViewController: EditorViewController(url: url))
        nav.modalPresentationStyle = .fullScreen
        (presentedViewController ?? self).present(nav, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        DispatchQueue.global(qos: .utility).async { NotesFolder.save(url) }
        revealDocument(at: url, importIfNeeded: false)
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
