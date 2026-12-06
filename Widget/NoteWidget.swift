import AppIntents
import SwiftUI
import WidgetKit

/// The home screen widget. It shows the first lines of one note (see `Pinned`), with the colors and the font of the app.
/// A tap on a box ticks it. A tap on other places opens the note in the app.
/// A long press > Edit Widget lets the user pick the note from the notes that the app opened.
@main
struct NoteWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Note", intent: PickNote.self, provider: Provider()) { entry in
            NoteView(entry: entry).containerBackground(for: .widget) { WidgetLook().color(.background, Color(.systemBackground)) }
        }
        .configurationDisplayName("Note")
        .description("Shows one note. Touch and hold the widget and tap Edit Widget to pick the note.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    }
}

struct Entry: TimelineEntry {
    var date = Date()
    var path = ""
    var name: String
    var text: String
}

struct Provider: AppIntentTimelineProvider {
    private func entry(_ pick: PickNote) -> Entry {
        guard let note = Pinned.note(pick.note?.id) else { return Entry(name: "", text: "") }
        return Entry(path: note.path, name: note.name, text: Pinned.text(note.path))
    }
    func placeholder(in context: Context) -> Entry { Entry(name: "Shopping", text: "- [x] Bread\n- [ ] Milk\n- [ ] Apples") }
    func snapshot(for pick: PickNote, in context: Context) async -> Entry {
        let now = entry(pick)
        return context.isPreview && now.name.isEmpty ? placeholder(in: context) : now
    }
    func timeline(for pick: PickNote, in context: Context) async -> Timeline<Entry> {
        let now = entry(pick)
        // Newer text from the file, when the widget can open it. It asks for a new timeline when the text changed.
        // ponytail: the system can stop the widget before a slow write ends. The tick then waits until the app is active.
        if !now.path.isEmpty { Pinned.sync([now.path], wait: 0) }
        return Timeline(entries: [now], policy: .after(Date().addingTimeInterval(3600)))
    }
}

struct TickTodo: AppIntent {
    static var title: LocalizedStringResource = "Tick Item"
    static var isDiscoverable = false
    @Parameter(title: "Note") var path: String
    @Parameter(title: "Line") var line: Int
    @Parameter(title: "Text") var text: String
    init() {}
    init(path: String, line: Int, text: String) { self.path = path; self.line = line; self.text = text }
    func perform() async throws -> some IntentResult {
        Pinned.tick(path, line: line, expect: text)
        return .result()
    }
}

/// Colors and font of the app (`Pinned.look`). Apple's colors when the theme of the app is System.
struct WidgetLook {
    /// The same sequence as `Look.Part` in the app.
    enum Part: Int { case background, text, heading, link, quote, code, accent }
    private let look = Pinned.look

    func color(_ part: Part, _ system: Color) -> Color {
        guard let hex = look["colors"] as? [Int], hex.indices.contains(part.rawValue) else { return system }
        let v = hex[part.rawValue]
        return Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
    func font(_ style: Font.TextStyle, size: CGFloat) -> Font {
        let kind = look["font"] as? Int ?? 0
        if kind == 4, let family = look["family"] as? String, !family.isEmpty { return .custom(family, size: size, relativeTo: style) }
        return .system(style, design: [.default, .serif, .rounded, .monospaced][min(max(kind, 0), 3)])
    }
}

struct NoteView: View {
    var entry: Entry
    @Environment(\.widgetFamily) private var family

    private func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }

    var body: some View {
        let big = family == .systemLarge || family == .systemExtraLarge
        let look = WidgetLook()
        let text = look.color(.text, .primary), dim = look.color(.quote, .secondary)
        VStack(alignment: .leading, spacing: 4) {
            if entry.name.isEmpty {
                Text("No note yet").font(look.font(.headline, size: 17).bold()).foregroundStyle(text)
                Text("Open a note in Markdowner. Then touch and hold this widget and tap Edit Widget to pick the note.")
                    .font(look.font(.footnote, size: 13)).foregroundStyle(dim)
            } else {
                Text(entry.name).font(look.font(.caption, size: 12).weight(.semibold)).foregroundStyle(dim).lineLimit(1)
                ForEach(Pinned.lines(entry.text, max: big ? 13 : 5), id: \.number) { line in
                    Group { switch line.kind {
                    case .heading: Text(inline(line.text)).bold().foregroundStyle(look.color(.heading, .primary)).lineLimit(1)
                    case .todo(let done):
                        HStack(alignment: .center, spacing: 6) {
                            Button(intent: TickTodo(path: entry.path, line: line.number, text: line.raw)) {
                                Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.system(size: 20)).foregroundStyle(done ? look.color(.accent, .accentColor) : dim)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(done ? "Done" : "Not done")
                            Text(inline(line.text)).foregroundStyle(done ? dim : text).lineLimit(1)
                        }
                    case .bullet: Text("• ") + Text(inline(line.text))
                    case .text: Text(inline(line.text)).lineLimit(1)
                    } }
                    .padding(.leading, CGFloat(min(line.indent, 12)) * 5)
                }
                .font(look.font(.subheadline, size: 15))
                .foregroundStyle(text)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL({
            var link = URLComponents(string: "markdowner://note")
            link?.queryItems = [URLQueryItem(name: "path", value: entry.path)]
            return link?.url
        }())
    }
}
