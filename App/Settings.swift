import SwiftUI
import UniformTypeIdentifiers

/// App settings. Stored in UserDefaults. The settings screen writes them, the editor reads them.
enum Settings {
    private static var d: UserDefaults { .standard }
    /// 0 = same as the phone, 1 = light, 2 = dark.
    static var appearance: UIUserInterfaceStyle { UIUserInterfaceStyle(rawValue: d.integer(forKey: "appearance")) ?? .unspecified }
    static var design: UIFontDescriptor.SystemDesign { [.default, .serif, .rounded, .monospaced, .default][min(max(d.integer(forKey: "font"), 0), 4)] }
    /// A font family by name. Only for the font choice "Other".
    static var fontFamily: String { d.integer(forKey: "font") == 4 ? d.string(forKey: "fontFamily") ?? "Georgia" : "" }
    /// The air between the lines of a paragraph, as a part of the text size.
    static var lineGap: CGFloat { d.object(forKey: "lineGap") == nil ? 0.1 : d.double(forKey: "lineGap") }
    /// How thick the lines of the letters are, as a `UIFont.Weight` number: -0.6 thin, -0.4 light, 0 regular, 0.23 medium. Bold text stays bold.
    static var textWeight: CGFloat { d.double(forKey: "textWeight") }
    static var textScale: CGFloat { let v = d.double(forKey: "textScale"); return v == 0 ? 1 : v }
    static var livePreview: Bool { d.object(forKey: "livePreview") as? Bool ?? true }
    static var richTables: Bool { d.object(forKey: "richTables") as? Bool ?? true }
    static var linkedTodos: Bool { d.object(forKey: "linkedTodos") as? Bool ?? true }
    static var sinkTodos: Bool { d.bool(forKey: "sinkTodos") }
    static var readOnly: Bool { d.bool(forKey: "readOnly") }
    /// A switch by its key (`Shortcut.toggles`). All of them are on by default, but Read Only.
    static func isOn(_ key: String) -> Bool { d.object(forKey: key) as? Bool ?? (key != "readOnly") }
    static func toggle(_ key: String) { d.set(!isOn(key), forKey: key) }
    /// iPad and Mac only (a Mac runs the iPad app).
    /// On by default on the iPad and the Mac, off by default on the iPhone.
    static var sidebar: Bool { d.object(forKey: "sidebar") == nil || d.bool(forKey: "sidebar") }
    /// Where a new picture goes. See `EditorCommands.pictureFolder`.
    static func pictureFolder(note: String) -> String {
        EditorCommands.pictureFolder(mode: d.integer(forKey: "pictureFolder"), custom: d.string(forKey: "pictureFolderName") ?? "", note: note)
    }
    /// Changes when the editor must draw the text again.
    static var textSignature: String { "\(d.integer(forKey: "font")) \(fontFamily) \(textScale) \(textWeight) \(lineGap) \(livePreview) \(richTables) \(readOnly) \(Look.name) \(Look.stored)" }

    static var licenses: String { Bundle.main.url(forResource: "Licenses", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "" }

    /// Posted when the Settings sheet is gone. `SceneDelegate` then applies the Sidebar switch.
    static let closed = Notification.Name("SettingsClosed")
    private final class Host: UIHostingController<SettingsView> {
        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            if isBeingDismissed { NotificationCenter.default.post(name: Settings.closed, object: nil) }
        }
    }

    static func present(from vc: UIViewController) {
        let host = Host(rootView: SettingsView(showGuide: { [weak vc] in
            vc?.dismiss(animated: true) { if let vc { Onboarding.present(from: vc) } }
        }))
        vc.present(host, animated: true)
    }
}

/// The colors of the note. Theme "" = Apple's colors (light and dark). All other themes have fixed colors.
enum Look {
    enum Part: Int, CaseIterable {
        case background, text, heading, link, quote, code, accent, comment, keyword, string, number, bold, codeText
        var label: String { ["Background", "Text", "Headings", "Links", "Quotes", "Code Background", "Accent", "Comments", "Keywords", "Strings", "Numbers", "Bold", "Code Text"][rawValue] }
        var system: UIColor { [.systemBackground, .label, .label, .link, .secondaryLabel, .secondarySystemBackground, .systemBlue, .systemGray, .systemPurple, .systemRed, .systemBlue, .label, .label][rawValue] }
    }
    /// One number for each `Part`, in that sequence. No number for `bold` and `codeText`: they are the text color (see `load`).
    static let presets: [(name: String, colors: [Int])] = [
        ("Solarized Light", [0xfdf6e3, 0x586e75, 0xcb4b16, 0x268bd2, 0x839496, 0xeee8d5, 0x2aa198, 0x93a1a1, 0x859900, 0x2aa198, 0xd33682]),
        ("Catppuccin Latte", [0xeff1f5, 0x4c4f69, 0x8839ef, 0x1e66f5, 0x6c6f85, 0xe6e9ef, 0x1e66f5, 0x9ca0b0, 0x8839ef, 0x40a02b, 0xfe640b]),
        ("Nord", [0x2e3440, 0xd8dee9, 0x88c0d0, 0x81a1c1, 0x9aa5b8, 0x3b4252, 0x88c0d0, 0x7b88a1, 0x81a1c1, 0xa3be8c, 0xb48ead]),
        ("Dracula", [0x282a36, 0xf8f8f2, 0xbd93f9, 0x8be9fd, 0x9ea8c7, 0x343746, 0xff79c6, 0x6272a4, 0xff79c6, 0xf1fa8c, 0xbd93f9]),
        ("Tokyo Night", [0x1a1b26, 0xc0caf5, 0x7aa2f7, 0x7dcfff, 0x9aa5ce, 0x24283b, 0xbb9af7, 0x565f89, 0xbb9af7, 0x9ece6a, 0xff9e64]),
    ]
    static var name: String { UserDefaults.standard.string(forKey: "theme") ?? "" }
    /// The theme that the user changes now. "Save Theme…" puts a copy with a name in `saved`.
    static var custom: [Int] { UserDefaults.standard.array(forKey: "customTheme") as? [Int] ?? [] }
    /// The themes that the user saved: name to numbers.
    static var saved: [String: [Int]] { UserDefaults.standard.dictionary(forKey: "themes") as? [String: [Int]] ?? [:] }
    /// The numbers of the theme in use. Empty for the System theme.
    static var stored: [Int] { name == "Custom" ? custom : presets.first { $0.name == name }?.colors ?? saved[name] ?? [] }

    private(set) static var colors = load()
    /// Call after the theme setting changed.
    static func reload() { colors = load() }
    static func color(_ part: Part) -> UIColor { colors[part.rawValue] }
    /// The marks of markdown (#, **, …) while they show.
    static var marker: UIColor { name.isEmpty ? .tertiaryLabel : color(.quote).withAlphaComponent(0.6) }
    /// A fixed theme makes the app light or dark by its background.
    static var style: UIUserInterfaceStyle {
        guard !name.isEmpty else { return Settings.appearance }
        var white: CGFloat = 0
        color(.background).getWhite(&white, alpha: nil)
        return white < 0.5 ? .dark : .light
    }

    /// The code background for text that the user can select. The selection highlight is below the text layer, so an opaque fill hides it.
    /// This fill is 30 % opaque. On the note background it gives the same color as `color(.code)`.
    static var codeFill: UIColor {
        UIColor { t in
            let rgb = { (color: UIColor) -> [CGFloat] in
                var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
                color.resolvedColor(with: t).getRed(&r, green: &g, blue: &b, alpha: nil)
                return [r, g, b]
            }
            let c = rgb(color(.code)), b = rgb(color(.background))
            let v = (0..<3).map { min(max((c[$0] - 0.7 * b[$0]) / 0.3, 0), 1) }
            return UIColor(red: v[0], green: v[1], blue: v[2], alpha: 0.3)
        }
    }

    /// The sidebar: the note background, a little darker.
    /// ponytail: made from the background. Make it color 12 of the theme (`Part`, presets, saved custom themes, widget) when the user wants to choose it.
    static var sidebar: UIColor {
        UIColor { t in
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
            color(.background).resolvedColor(with: t).getRed(&r, green: &g, blue: &b, alpha: nil)
            let f: CGFloat = r + g + b < 1.5 ? 0.82 : 0.95 // a dark color needs a larger step to show
            return UIColor(red: r * f, green: g * f, blue: b * f, alpha: 1)
        }
    }

    /// The top bar gets the theme background. The System theme keeps Apple's bar.
    static func paint(_ bar: UINavigationBar?, _ background: UIColor = color(.background)) {
        let a = UINavigationBarAppearance()
        if !name.isEmpty {
            a.configureWithOpaqueBackground()
            a.backgroundColor = background
            a.shadowColor = .clear
            a.titleTextAttributes = [.foregroundColor: color(.text)]
            a.largeTitleTextAttributes = [.foregroundColor: color(.text)]
        }
        bar?.standardAppearance = a
        bar?.compactAppearance = a
        bar?.scrollEdgeAppearance = name.isEmpty ? nil : a
    }

    /// Mac: the title bar of the window (the strip with the three dots) gets the theme background.
    /// ponytail: an iPad app on a Mac has no API for this, so this goes to AppKit through the runtime. Remove it if Apple's review refuses it.
    static func paintMacWindows() {
        guard Platform.isMac, let app = (NSClassFromString("NSApplication") as? NSObject.Type)?.value(forKey: "sharedApplication") as? NSObject,
              let windows = app.value(forKey: "windows") as? [NSObject], let nsColor = NSClassFromString("NSColor") as? NSObject.Type else { return }
        let make = NSSelectorFromString("colorWithCGColor:")
        for w in windows where w.responds(to: NSSelectorFromString("setTitlebarAppearsTransparent:")) && nsColor.responds(to: make) {
            w.setValue(!name.isEmpty, forKey: "titlebarAppearsTransparent")
            let part = name.isEmpty ? UIColor.systemBackground : color(.background)
            let cg = part.resolvedColor(with: UITraitCollection(userInterfaceStyle: style == .unspecified ? UITraitCollection.current.userInterfaceStyle : style)).cgColor
            if let c = nsColor.perform(make, with: cg)?.takeUnretainedValue() { w.setValue(c, forKey: "backgroundColor") }
        }
    }

    private static func load() -> [UIColor] {
        var hex = stored
        // Fixed themes, and themes from before the Bold color and the Code Text color: these two are the text color.
        while hex.count >= Part.bold.rawValue, hex.count < Part.allCases.count { hex.append(hex[Part.text.rawValue]) }
        guard hex.count == Part.allCases.count else { return Part.allCases.map(\.system) }
        return hex.map { UIColor(red: CGFloat($0 >> 16 & 255) / 255, green: CGFloat($0 >> 8 & 255) / 255, blue: CGFloat($0 & 255) / 255, alpha: 1) }
    }
    static func hex(_ color: UIColor, dark: Bool) -> Int {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        color.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light)).getRed(&r, green: &g, blue: &b, alpha: nil)
        let byte = { (v: CGFloat) in Int((min(max(v, 0), 1) * 255).rounded()) }
        return byte(r) << 16 | byte(g) << 8 | byte(b)
    }
}

/// Settings > Colors and Font. A sample on top shows the look at once.
struct ThemePage: View {
    @AppStorage("theme") private var name = ""
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("font") private var font = 0
    @AppStorage("fontFamily") private var fontFamily = "Georgia"
    @AppStorage("lineGap") private var lineGap = 0.1
    @AppStorage("textWeight") private var weight = 0.0
    @AppStorage("textScale") private var textScale = 1.0
    @State private var colors = Look.colors
    @State private var saved = Look.saved
    @State private var naming = false
    @State private var newName = ""
    @Environment(\.colorScheme) private var scheme

    private func c(_ part: Look.Part) -> Color { Color(colors[part.rawValue]) }
    private func pick(_ theme: String) { name = theme; Look.reload(); colors = Look.colors }
    private func row(_ t: String) -> some View {
        Button { pick(t) } label: {
            HStack {
                Text(t.isEmpty ? "System" : t)
                Spacer()
                if t == name { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
        }.tint(.primary)
    }
    /// The colors of a deleted theme stay on screen as the Custom theme.
    private func delete(_ t: String) {
        if t == name { UserDefaults.standard.set(saved[t], forKey: "customTheme"); pick("Custom") }
        saved[t] = nil
        UserDefaults.standard.set(saved, forKey: "themes")
    }
    private var cleanName: String { newName.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        let theme = Theme()
        let f = { (k: CGFloat, bold: Bool, mono: Bool) in Font(theme.font(size: 17 * k * textScale, bold: bold, mono: mono) as CTFont) }
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6 + 17 * lineGap) {
                    Text("Trip to the Lake").font(f(1.45, true, false)).foregroundStyle(c(.heading))
                    (Text("Pack the ") + Text("tent").font(f(1, true, false)).foregroundColor(c(.bold)) + Text(" and read the ") + Text("checklist").foregroundColor(c(.link)) + Text(" first."))
                        .font(f(1, false, false)).foregroundStyle(c(.text))
                    HStack(spacing: 8) {
                        Rectangle().fill(Color(.separator)).frame(width: 3)
                        Text("A quote looks like this.").font(f(1, false, false)).foregroundStyle(c(.quote))
                    }.fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(c(.accent))
                        Text("Buy food").font(f(1, false, false)).foregroundStyle(c(.text))
                    }
                    (Text("let ").foregroundColor(c(.keyword)) + Text("days = ") + Text("3").foregroundColor(c(.number))
                        + Text(" + ") + Text("\"two\"").foregroundColor(c(.string)) + Text(" // sum").foregroundColor(c(.comment)))
                        .font(f(1, false, true)).foregroundStyle(c(.codeText))
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(c(.code), in: RoundedRectangle(cornerRadius: 8))
                }
                .lineSpacing(17 * lineGap)
                .padding(.vertical, 6)
                .listRowBackground(c(.background))
                .accessibilityLabel("Sample of the theme")
            }
            Section("Theme") {
                ForEach([""] + Look.presets.map(\.name), id: \.self) { row($0) }
                ForEach(saved.keys.sorted(), id: \.self) { t in
                    row(t)
                        .swipeActions { Button("Delete", role: .destructive) { delete(t) } }
                        .contextMenu { Button("Delete", role: .destructive) { delete(t) } }
                }
                row("Custom")
                if name == "Custom" { Button("Save Theme…") { newName = ""; naming = true } }
                if name.isEmpty {
                    Picker("Light or Dark", selection: $appearance) {
                        Text("Same as Phone").tag(0)
                        Text("Light").tag(1)
                        Text("Dark").tag(2)
                    }.pickerStyle(.segmented)
                }
            }
            Section("Font") {
                Picker("Font", selection: $font) {
                    Text("System").tag(0)
                    Text("Serif").tag(1)
                    Text("Rounded").tag(2)
                    Text("Mono").tag(3)
                    Text("Other").tag(4)
                }
                if font == 4 {
                    Picker("Family", selection: $fontFamily) {
                        ForEach(UIFont.familyNames.sorted(), id: \.self) { Text($0).font(.custom($0, size: 17)).tag($0) }
                    }.pickerStyle(.navigationLink)
                }
                Picker("Weight", selection: $weight) {
                    Text("Thin").tag(-0.6)
                    Text("Light").tag(-0.4)
                    Text("Regular").tag(0.0)
                    Text("Medium").tag(0.23)
                }
                Stepper("Size: \(Int((textScale * 100).rounded())) %", value: $textScale, in: 0.8...1.6, step: 0.1)
                Stepper("Line Gap: \(Int((lineGap * 100).rounded())) %", value: $lineGap, in: 0...0.6, step: 0.05)
            }
            Section {
                ForEach(Look.Part.allCases, id: \.rawValue) { part in
                    ColorPicker(part.label, selection: Binding(get: { c(part) }, set: { new in
                        colors[part.rawValue] = UIColor(new)
                        UserDefaults.standard.set(colors.map { Look.hex($0, dark: scheme == .dark) }, forKey: "customTheme")
                        pick("Custom")
                    }), supportsOpacity: false)
                }
            } header: {
                Text("Colors")
            } footer: {
                Text("A change of a color makes the theme Custom. It starts from the theme that you see now. \"Save Theme…\" keeps the Custom theme with a name.")
            }
        }
        .navigationTitle("Colors and Font")
        .alert("Save Theme", isPresented: $naming) {
            TextField("Name", text: $newName)
            Button("Save") {
                saved[cleanName] = Look.custom // the same name again writes over that theme
                UserDefaults.standard.set(saved, forKey: "themes")
                pick(cleanName)
            }.disabled(cleanName.isEmpty || (["Custom", "System"] + Look.presets.map(\.name)).contains(cleanName))
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct SettingsView: View {
    var showGuide: () -> Void = {}
    @AppStorage("theme") private var theme = ""
    @AppStorage("livePreview") private var livePreview = true
    @AppStorage("richTables") private var richTables = true
    @AppStorage("linkedTodos") private var linkedTodos = true
    @AppStorage("sinkTodos") private var sinkTodos = false
    @AppStorage("readOnly") private var readOnly = false
    @AppStorage("sidebar") private var sidebar = true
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
                // Order (the owner, 2026-12-09): how a note looks, how it edits, where the files are, then the keyboard.
                // A switch with a help text is its own section: one section has only one footer.
                Section("Look") {
                    NavigationLink { ThemePage() } label: { LabeledContent("Colors and Font", value: theme.isEmpty ? "System" : theme) }
                    Picker("App Icon", selection: $darkIcon) {
                        Text("Light").tag(false)
                        Text("Dark").tag(true)
                    }
                    .onChange(of: darkIcon) { _, dark in UIApplication.shared.setAlternateIconName(dark ? "AppIconDark" : nil) }
                }
                Section {
                    Toggle("Live Preview", isOn: $livePreview)
                    Toggle("Table Editor", isOn: $richTables).disabled(!livePreview)
                } header: {
                    Text("Editing")
                } footer: {
                    Text("Live Preview hides the markdown marks until the cursor is in them. Table Editor lets you type in the cells of a table.")
                }
                Section {
                    Toggle("Linked Checkboxes", isOn: $linkedTodos)
                } footer: {
                    Text("A tick on an item also ticks the items nested below it. An item with nested items is ticked when all of them are ticked.")
                }
                Section {
                    Toggle("Checked Items to Bottom", isOn: $sinkTodos)
                } footer: {
                    Text("A tick moves the item below the open items of its list. This works in the widget too.")
                }
                Section {
                    Toggle("Read Only", isOn: $readOnly)
                } footer: {
                    Text("Notes open for reading only. The keyboard stays away. You can select and copy text.")
                }
                Section {
                    Button(folder.isEmpty ? "Choose Notes Folder…" : "Change Notes Folder…") { picking = true }
                } header: {
                    Text("Notes and Files")
                } footer: {
                    Text(folder.isEmpty ? "Pick the folder that holds your notes. Then the pictures next to a note can load." : "Notes folder now: \(folder)")
                }
                Section {
                    Toggle("Sidebar", isOn: $sidebar)
                } footer: {
                    Text("The notes folder shows as a list \(Platform.isPhone ? "that slides over the note" : "next to the note"). The change shows when you close Settings.")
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
                } header: {
                    Text("Keyboard")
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
            ForEach(["App", "Text", "Table"], id: \.self) { part in
                Section(part) {
                    ForEach(list.indices.filter { i in
                        let app = Shortcut.app.contains(list[i].command)
                        if list[i].command == .sidebar && !Settings.sidebar { return false }
                        return part == "App" ? app : !app && list[i].table == (part == "Table")
                    }, id: \.self) { i in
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

/// The command palette: a search field and the list of commands. Return runs the first one.
/// ponytail: no arrow keys in the list. Type more letters or tap. Add a selected row when that is not enough.
struct Palette: View {
    let items: [Shortcut]
    let run: (Command?) -> Void // nil = closed with no command
    @State private var query = ""
    @FocusState private var typing: Bool

    private var hits: [Shortcut] {
        query.isEmpty ? items : items.compactMap { s in EditorCommands.fuzzy(query, in: s.label).map { ($0, s) } }.sorted { $0.0 < $1.0 }.map(\.1)
    }

    var body: some View {
        List(hits, id: \.label) { s in
            Button { run(s.command) } label: {
                HStack {
                    Text(s.label)
                    if let key = Shortcut.toggles[s.command], Settings.isOn(key) { Image(systemName: "checkmark").foregroundStyle(.secondary) }
                    Spacer()
                    Text(s.keys).foregroundStyle(.secondary)
                }
            }.tint(.primary)
        }
        .listStyle(.plain)
        .safeAreaInset(edge: .top) {
            HStack {
                TextField("Command", text: $query).focused($typing).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .onSubmit { run(hits.first?.command) }
                Button("Cancel") { run(nil) }.keyboardShortcut(.cancelAction)
            }.padding().background(.bar)
        }
        .onAppear { typing = true }
    }
}

/// The notes that the app opened last, the newest first, with a search field. Return opens the first one: the note before this one.
struct RecentNotes: View {
    let notes: [Pinned.Note]
    let open: (Pinned.Note?) -> Void // nil = closed with no note
    @State private var query = ""
    @FocusState private var typing: Bool

    private var hits: [Pinned.Note] {
        query.isEmpty ? notes : notes.compactMap { n in EditorCommands.fuzzy(query, in: n.name).map { ($0, n) } }.sorted { $0.0 < $1.0 }.map(\.1)
    }

    var body: some View {
        List(hits, id: \.path) { n in
            Button { open(n) } label: {
                VStack(alignment: .leading) {
                    Text(n.name)
                    Text((n.path as NSString).deletingLastPathComponent.components(separatedBy: "/").suffix(2).joined(separator: "/")).font(.caption).foregroundStyle(.secondary)
                }
            }.tint(.primary)
        }
        .listStyle(.plain)
        .overlay { if notes.isEmpty { Text("No other notes yet").foregroundStyle(.secondary) } }
        .safeAreaInset(edge: .top) {
            HStack {
                TextField("Recent Notes", text: $query).focused($typing).autocorrectionDisabled().textInputAutocapitalization(.never)
                    .onSubmit { open(hits.first) }
                Button("Cancel") { open(nil) }.keyboardShortcut(.cancelAction)
            }.padding().background(.bar)
        }
        .onAppear { typing = true }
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
