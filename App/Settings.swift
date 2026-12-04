import SwiftUI
import UniformTypeIdentifiers

/// App settings. Stored in UserDefaults. The settings screen writes them, the editor reads them.
enum Settings {
    private static var d: UserDefaults { .standard }
    /// 0 = same as the phone, 1 = light, 2 = dark.
    static var appearance: UIUserInterfaceStyle { UIUserInterfaceStyle(rawValue: d.integer(forKey: "appearance")) ?? .unspecified }
    static var design: UIFontDescriptor.SystemDesign { [.default, .serif, .rounded, .monospaced][min(max(d.integer(forKey: "font"), 0), 3)] }
    static var textScale: CGFloat { let v = d.double(forKey: "textScale"); return v == 0 ? 1 : v }
    static var livePreview: Bool { d.object(forKey: "livePreview") as? Bool ?? true }
    static var richTables: Bool { d.object(forKey: "richTables") as? Bool ?? true }
    static var linkedTodos: Bool { d.object(forKey: "linkedTodos") as? Bool ?? true }
    static var readOnly: Bool { d.bool(forKey: "readOnly") }
    /// Where a new picture goes. See `EditorCommands.pictureFolder`.
    static func pictureFolder(note: String) -> String {
        EditorCommands.pictureFolder(mode: d.integer(forKey: "pictureFolder"), custom: d.string(forKey: "pictureFolderName") ?? "", note: note)
    }
    /// Changes when the editor must draw the text again.
    static var textSignature: String { "\(d.integer(forKey: "font")) \(textScale) \(livePreview) \(richTables) \(readOnly)" }

    static var licenses: String { Bundle.main.url(forResource: "Licenses", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "" }

    static func present(from vc: UIViewController) {
        let host = UIHostingController(rootView: SettingsView(showGuide: { [weak vc] in
            vc?.dismiss(animated: true) { if let vc { Onboarding.present(from: vc) } }
        }))
        host.sheetPresentationController?.detents = [.medium(), .large()]
        vc.present(host, animated: true)
    }
}

struct SettingsView: View {
    var showGuide: () -> Void = {}
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("font") private var font = 0
    @AppStorage("textScale") private var textScale = 1.0
    @AppStorage("livePreview") private var livePreview = true
    @AppStorage("richTables") private var richTables = true
    @AppStorage("linkedTodos") private var linkedTodos = true
    @AppStorage("readOnly") private var readOnly = false
    @AppStorage("notesFolderName") private var folder = ""
    @AppStorage("pictureFolder") private var pictureFolder = 0
    @AppStorage("pictureFolderName") private var pictureFolderName = ""
    @State private var picking = false
    @State private var licenses = false
    @State private var darkIcon = UIApplication.shared.alternateIconName != nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Theme") {
                    Picker("Theme", selection: $appearance) {
                        Text("Same as Phone").tag(0)
                        Text("Light").tag(1)
                        Text("Dark").tag(2)
                    }.pickerStyle(.segmented)
                    Picker("App Icon", selection: $darkIcon) {
                        Text("Light").tag(false)
                        Text("Dark").tag(true)
                    }
                    .onChange(of: darkIcon) { _, dark in UIApplication.shared.setAlternateIconName(dark ? "AppIconDark" : nil) }
                }
                Section("Text") {
                    Picker("Font", selection: $font) {
                        Text("System").tag(0)
                        Text("Serif").tag(1)
                        Text("Rounded").tag(2)
                        Text("Mono").tag(3)
                    }
                    Stepper("Size: \(Int((textScale * 100).rounded())) %", value: $textScale, in: 0.8...1.6, step: 0.1)
                    Toggle("Live Preview", isOn: $livePreview)
                    Toggle("Table Editor", isOn: $richTables).disabled(!livePreview)
                }
                Section {
                    Toggle("Read Only", isOn: $readOnly)
                } footer: {
                    Text("Notes open for reading only. The keyboard stays away. You can select and copy text.")
                }
                Section {
                    Toggle("Linked Checkboxes", isOn: $linkedTodos)
                } footer: {
                    Text("A tick on an item also ticks the items nested below it. An item with nested items is ticked when all of them are ticked.")
                }
                Section {
                    Button(folder.isEmpty ? "Choose Notes Folder…" : "Change Notes Folder…") { picking = true }
                } header: {
                    Text("Notes Folder")
                } footer: {
                    Text(folder.isEmpty ? "Pick the folder that holds your notes. Then the pictures next to a note can load." : "Now: \(folder)")
                }
                Section {
                    Picker("New Pictures", selection: $pictureFolder) {
                        Text("Next to the Note").tag(0)
                        Text("assets").tag(1)
                        Text("Note Name.assets").tag(2)
                        Text("Other Folder").tag(3)
                    }
                    if pictureFolder == 3 {
                        TextField("Folder name, for example pictures", text: $pictureFolderName)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                } footer: {
                    Text("Where the app puts a photo that you add to a note. The folder is next to the note. The app makes it when it is not there.")
                }
                Section {
                    NavigationLink("Keyboard Shortcuts") { ShortcutsPage() }
                } footer: {
                    Text("For a keyboard that you connect to the iPhone or iPad.")
                }
                Section("About") {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                    Button("Licenses") { licenses = true }
                    Button("Show Welcome Guide") { showGuide() }
                }
            }
            .navigationTitle("Settings")
            .navigationDestination(isPresented: $licenses) {
                ScrollView { Text(Settings.licenses).font(.footnote).padding() }.navigationTitle("Licenses")
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
                guard case .success(let url) = result else { return }
                folder = url.lastPathComponent
                DispatchQueue.global(qos: .utility).async { NotesFolder.save(url) }
            }
        }
    }
}

/// Settings > Keyboard Shortcuts. A tap on a command opens a sheet that waits for the new keys.
struct ShortcutsPage: View {
    @State private var list = Shortcut.current
    @State private var editing: Int?
    @State private var clash = ""

    var body: some View {
        List {
            ForEach([false, true], id: \.self) { table in
                Section(table ? "Table" : "Text") {
                    ForEach(list.indices.filter { list[$0].table == table }, id: \.self) { i in
                        Button { clash = ""; editing = i } label: { LabeledContent(list[i].label, value: list[i].keys) }.tint(.primary)
                    }
                }
            }
            Section {
                Text("Tap a command to change its keys. You need a connected keyboard for that. The table commands work while the cursor is in a table.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section {
                Button("Reset to Defaults", role: .destructive) { Shortcut.reset(); list = Shortcut.current }
            }
        }
        .navigationTitle("Keyboard Shortcuts")
        .sheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            VStack(spacing: 16) {
                Text(editing.map { list[$0].label } ?? "").font(.headline)
                Text("Press the new keys on the keyboard. Use Command or Control.").multilineTextAlignment(.center)
                Text(clash).foregroundStyle(.red)
                Button("Cancel") { editing = nil }
                KeyCatcher { input, flags in
                    guard let i = editing else { return }
                    if let other = list.indices.first(where: { $0 != i && list[$0].input == input && list[$0].flags == flags }) {
                        clash = "\(list[other].label) uses \(list[other].keys)."
                        return
                    }
                    Shortcut.set(list[i].command, input: input, flags: flags)
                    list = Shortcut.current
                    editing = nil
                }.frame(width: 0, height: 0)
            }
            .padding()
            .presentationDetents([.medium])
        }
    }
}

/// Takes the keyboard focus and reports the next key press that has Command or Control.
struct KeyCatcher: UIViewRepresentable {
    var got: (String, UIKeyModifierFlags) -> Void

    final class Catcher: UIView {
        var got: (String, UIKeyModifierFlags) -> Void = { _, _ in }
        override var canBecomeFirstResponder: Bool { true }
        override func didMoveToWindow() { if window != nil { DispatchQueue.main.async { self.becomeFirstResponder() } } }
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            guard let key = presses.first?.key else { return super.pressesBegan(presses, with: event) }
            let flags = key.modifierFlags.intersection([.command, .control, .alternate, .shift])
            var input = Shortcut.clean(key.charactersIgnoringModifiers)
            // With Shift, iOS can report "*" for the 8 key. A key command needs "8". The digit keys are key codes 30 (1) to 39 (0).
            // ponytail: only the digits are mapped back. Shift with other symbol keys (for example "?") is saved as iOS reports it.
            if (30...39).contains(key.keyCode.rawValue) { input = String((key.keyCode.rawValue - 29) % 10) }
            guard !input.isEmpty, !flags.isDisjoint(with: [.command, .control]) else { return super.pressesBegan(presses, with: event) }
            got(input, flags)
        }
    }

    func makeUIView(context: Context) -> Catcher { Catcher() }
    func updateUIView(_ v: Catcher, context: Context) { v.got = got }
}
