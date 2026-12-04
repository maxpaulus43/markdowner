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
