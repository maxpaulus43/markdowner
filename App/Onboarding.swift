import SwiftUI
import UniformTypeIdentifiers

/// The welcome guide (first start, and "Show Welcome Guide" in Settings) and the sample note.
enum Onboarding {
    static let seenKey = "welcomed"
    static let sampleName = "Welcome to Markdowner.md"

    static func present(from vc: UIViewController) {
        let root = vc.view.window?.rootViewController
        guard root is BrowserController || root is SidebarController else { return }
        weak var shown: UIViewController?
        let host = UIHostingController(rootView: OnboardingView { openSample in
            shown?.dismiss(animated: true) {
                guard openSample, let url = sampleNote() else { return }
                if let sidebar = root as? SidebarController { sidebar.open(url) } else { (root as? BrowserController)?.open(url) }
            }
        })
        shown = host
        vc.present(host, animated: true) { UserDefaults.standard.set(true, forKey: seenKey) }
    }

    /// The sample note in "On My iPhone > Markdowner". A note that is there already stays as it is: it can hold the user's text.
    static func sampleNote() -> URL? {
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return nil }
        for name in [sampleName, "welcome-picture.svg"] {
            let to = docs.appendingPathComponent(name)
            if !fm.fileExists(atPath: to.path), let from = Bundle.main.url(forResource: name, withExtension: nil) { try? fm.copyItem(at: from, to: to) }
        }
        let note = docs.appendingPathComponent(sampleName)
        return fm.fileExists(atPath: note.path) ? note : nil
    }
}

struct OnboardingView: View {
    /// true = open the sample note after the guide closes.
    let done: (Bool) -> Void
    @State private var page = 0
    @State private var picking = false
    @AppStorage("notesFolderName") private var folder = ""
    private let last = 4

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button("Skip") { done(false) }.opacity(page == last ? 0 : 1).accessibilityHidden(page == last)
            }
            .padding([.horizontal, .top])
            TabView(selection: $page) {
                welcome.tag(0)
                files.tag(1)
                editing.tag(2)
                keyboard.tag(3)
                finish.tag(4)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            // Own page dots: the system dots sit on top of the page text.
            HStack(spacing: 8) {
                ForEach(0...last, id: \.self) { i in Circle().fill(i == page ? Color.accentColor : Color(.tertiaryLabel)).frame(width: 7, height: 7) }
            }
            .padding(.top, 8).accessibilityHidden(true)
            VStack(spacing: 12) {
                Button { if page == last { done(true) } else { withAnimation { page += 1 } } } label: {
                    Text(page == last ? "Open the Sample Note" : "Continue").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).controlSize(.large)
                if page == last { Button("Start with My Own Notes") { done(false) } }
            }
            .padding()
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            guard case .success(let url) = result else { return }
            folder = url.lastPathComponent
            DispatchQueue.global(qos: .utility).async { NotesFolder.save(url) }
        }
    }

    private var welcome: some View {
        Page(symbol: "doc.richtext", title: "Welcome to Markdowner", text: "A markdown editor that shows the result while you type.") {
            Row("eye", "One screen", "No split view and no preview button. The marks hide when you move away from them.")
            Row("folder", "Your files", "A note is a normal .md file in a folder that you choose. No account. No data leaves your phone.")
            Row("tablecells", "More than text", "Tables, checklists, pictures, code with colors and Mermaid diagrams.")
        }
    }

    private var files: some View {
        Page(symbol: "externaldrive.badge.icloud", title: "Where to Keep Your Notes", text: "The first screen is the Files browser. You can open a note from all places that the Files app shows.") {
            Row("icloud", "iCloud Drive", "The best choice for most people. Your notes are on all your Apple devices.")
            Row("iphone", "On My iPhone", "The notes stay on this phone only.")
            Row("server.rack", "Network drive", "In the Files app, tap … and then Connect to Server. After that the drive shows here too.")
            VStack(alignment: .leading, spacing: 8) {
                Text("Keep all your notes in one folder and tell Markdowner which one. Then the pictures next to a note show, and links from one note to a different note work.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button(folder.isEmpty ? "Choose Notes Folder…" : "Change Notes Folder…") { picking = true }.buttonStyle(.bordered)
                if !folder.isEmpty { Label("Notes folder: \(folder)", systemImage: "checkmark.circle.fill").font(.subheadline).foregroundStyle(.green) }
            }
            .padding().frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var editing: some View {
        Page(symbol: "pencil.and.outline", title: "How to Edit", text: "Tap in the text and type. There is no save button. The note saves itself.") {
            Row("asterisk", "Marks come back", "Put the cursor in a word that is bold, a heading or a link. The markdown marks show and you can change them.")
            Row("photo", "Blocks", "A tap on a code block, a picture or a diagram shows its source text.")
            Row("tablecells", "Tables", "Tap a cell to type. Return goes to the next cell. Tap a handle on the edge to select, move or delete a row or column.")
            Row("checkmark.circle", "Checklists", "Tap a circle to tick it. Return makes the next item.")
            Row("list.bullet.indent", "Contents", "The button at the top right lists the headings of the note. The top bar hides while you read and comes back when you scroll up.")
        }
    }

    private var keyboard: some View {
        Page(symbol: "keyboard", title: "The Markdown Keyboard", text: "A bar sits above the keyboard. You do not need to type the markdown marks yourself.") {
            Row("arrow.uturn.backward", "The bar", "Undo, redo, checkbox, lists, heading, bold, italic, code, link and indent. Move the bar sideways to see all of them.")
            Row("square.grid.2x2", "The command panel", "This button, on the left of the bar, changes the keyboard into a grid with all commands: quote, code block, table, date, move line and more.")
            Row("tablecells", "In a table", "The panel shows table commands: add, move and delete rows and columns, and align a column.")
            Row("keyboard.chevron.compact.down", "Hide the keyboard", "The button on the right of the bar puts the keyboard away.")
        }
    }

    private var finish: some View {
        Page(symbol: "checkmark.seal", title: "You Are Ready", text: "The sample note shows each feature. You can try all of them there.") {
            Row("doc.text", "The sample note", "It is saved in On My iPhone, in the Markdowner folder. You can change it or delete it.")
            Row("plus", "A new note", "In the file browser, go to the folder that you want. Then tap Create Document.")
            Row("gearshape", "Settings", "The gear button has the theme, the font, the text size and Read Only mode for when you only want to read.")
            Row("arrow.counterclockwise", "See this again", "Settings, then Show Welcome Guide.")
        }
    }
}

private struct Page<Rows: View>: View {
    let symbol: String, title: String, text: String
    @ViewBuilder let rows: Rows

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Image(systemName: symbol).font(.system(size: 56)).foregroundStyle(.tint).accessibilityHidden(true)
                VStack(spacing: 8) {
                    Text(title).font(.title.bold()).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader)
                    Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                VStack(alignment: .leading, spacing: 20) { rows }
            }
            .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 16)
        }
    }
}

private struct Row: View {
    let symbol: String, title: String, text: String
    init(_ symbol: String, _ title: String, _ text: String) { self.symbol = symbol; self.title = title; self.text = text }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.tint).frame(width: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
