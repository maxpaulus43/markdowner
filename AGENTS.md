# Markdowner

An iOS markdown editor. It started as a personal app. Since 2026-12-03 the goal is an App Store release. Design model: typora.io (one surface, live preview).

## Decisions (agreed 2026-12-03)

| Topic | Decision |
|---|---|
| Platform | iPhone and iPad (`TARGETED_DEVICE_FAMILY` "1,2"; Apple does not let an app drop iPad after a release with it). iOS 17.0 or later (the owner, 2026-12-07). Native Swift. Paid Apple Developer account. |
| Home screen | The sidebar (see the next row). With Sidebar off: the Apple document browser (`UIDocumentBrowserViewController`). |
| Sidebar | The owner, 2026-12-07 (model: Apple Notes). A list of the files and folders of the notes folder next to the note, with search. On by default on all devices. On the iPhone it is a drawer on top of the note. Settings > Sidebar turns it off. |
| Folder access | The user picks the notes folder one time (folder picker, security-scoped bookmark). Reason: the browser gives access to one file only, and referenced images need the folder. |
| Storage priority | 1. Network drive (SMB through Files). 2. iCloud Drive. Google Drive: skipped for now. |
| Editor | Native `UITextView` with TextKit 2. No web view for text. |
| Live preview | Markdown marks hide when the cursor leaves the element. They show again when the cursor returns. |
| Images, Mermaid, code blocks | Render as embedded block views. Wide blocks scroll sideways. A block becomes raw text when the cursor enters it. |
| Tables | Table editor (model: Apple Notes), agreed 2026-12-03. The table never becomes raw text. Tap a cell to type. Return goes to the next cell and adds a row after the last cell. A tap on the handle above a column or left of a row selects it. The dots on the border make the selection larger (many rows or many columns). A drag on the handle moves the selection. A second tap on the handle opens the menu (add, align, delete). The first row is always the header. Settings toggle "Table Editor", default on. Off = raw text when the cursor enters, as the other blocks. |
| Mermaid | Bundled `mermaid.js` in an offscreen `WKWebView`, rendered to an image. Must work offline. |
| Math | LaTeX (agreed 2026-12-04). `$...$` in a line of text, `$$...$$` as a paragraph and a code block with the language `math`. Bundled MathJax (`App/mathjax-tex-svg.js`, SVG output) in the same hidden web view, rendered to a picture. Must work offline. The formula becomes raw text when the cursor enters it. |
| Export | Share button in the header with a menu: PDF, HTML, Markdown (agreed 2026-12-04). The file goes to Apple's share sheet (save, print, send). The HTML is one file: local pictures, diagrams and formulas are inside it. The PDF has pages (US Letter in a US region, A4 in the others). Bundled marked (`App/marked.min.js`) makes the HTML. Since 2026-12-09 (the owner): EPUB as a fourth file type, and two items that copy the note to the clipboard, "Copy as Image" and "Copy as Rich Text". |
| Add a picture | Agreed 2026-12-04 (model: Typora). Photo button on the keyboard bar and in the command panel opens Apple's photo picker (`PHPickerViewController`, no photo permission). Paste of a picture works too. The app saves the file and writes `![](path)` in its own paragraph. Settings "New Pictures": next to the note (default), `assets`, `<note name>.assets`, or a folder name the user types; all are relative to the note's folder. A PNG stays a PNG. All other types become a JPEG (longest side 2048 pixels, no location data). Paste: a picture that is not a photo (no JPEG or HEIC on the pasteboard, for example a Mac screenshot) becomes a PNG (the owner, 2026-12-08: the JPEG was not sharp). File name `IMG-yyyyMMdd-HHmmss`. The app never writes over a file. No camera and no upload to a server. |
| Find | Agreed 2026-12-07. Find and replace in the open note with Apple's find bar (`UIFindInteraction`). Contents menu: "Find in Note", "Find and Replace". Keys: Command-F, Option-Command-F. Read only: find only. While the bar is open the note shows as raw text, as with Live Preview off (the owner, 2026-12-07): the bar marks hits on the raw text, and tables, code, pictures and diagrams cover that text. |
| Save | Autosave. No save button. |
| Lists | `-`, `*`, `+` always show as a bullet. `- [ ]` always shows as a circle; a tap ticks it. Enter continues a list; Enter on an empty item ends it; Enter on an empty nested item moves it one level out (agreed 2026-12-03). Linked checkboxes (Settings toggle, default on): a tick on an item ticks all boxes nested below it; a box with nested boxes is ticked only when all of them are ticked. Checked Items to Bottom (the owner, 2026-12-10; Settings toggle `sinkTodos`, default off): a tick moves the item below the open items of its list, in the app, the widget and Siri. |
| Keyboard | Bar above the keyboard plus a command panel that takes the place of the keyboard (model: Bear). In a table the panel shows table commands. The commands change the raw table text. |
| Themes | Agreed 2026-12-05. Settings > Colors and Font: theme System (Apple's colors; same as phone / light / dark), 5 fixed themes (Solarized Light, Catppuccin Latte, Nord, Dracula, Tokyo Night) and one Custom theme. "Save Theme…" keeps the Custom theme with a name; the user can save many (the owner, 2026-12-08). 13 colors: background, text, headings, links, quotes, code background, accent, the code colors (comments, keywords, strings, numbers), bold (the owner, 2026-12-08) and code text (the owner, 2026-12-09); in the fixed themes bold and code text are the text color. A change of a color makes the theme Custom, from the colors on screen. A fixed theme makes the whole app light or dark by its background. Font: System, Serif, Rounded, Mono or Other (all font families of iOS). Weight: Thin, Light, Regular (default) or Medium (the owner, 2026-12-08: the text lines were too thick). A sample on top of the page shows the look at once. With a fixed or custom theme the top bar, the bar above the keyboard, the command panel and the sidebar have the theme background (the owner, 2026-12-07); the System theme keeps Apple's bars. Export keeps its plain look. |
| Settings | One sheet (gear button in the editor, in the browser and on the empty page of the sidebar). Parts (the owner, 2026-12-09): Look (Colors and Font with the text size, see Themes; App Icon: light is the default, dark is the other choice), Editing (Live Preview, Table Editor, Linked Checkboxes, Read Only: default off; no keyboard, no edits, no raw text, tables as plain views, select and copy work), Notes and Files (notes folder, Sidebar, New Pictures), Keyboard (the shortcuts), About. |
| Long press menus | Apple context menu (agreed 2026-12-04). Table cell (only while no keyboard is up): copy cell, copy table, add row above / below, add column before / after, delete row, delete column, delete table. Code block: copy code, copy as markdown, delete. Picture and diagram: view, copy picture, share, delete; a diagram also has "Edit Source". Link (only while no keyboard is up): open, copy link, share, edit link. Read only: no delete and no edit items. No menu on a checkbox or a heading (refused by the owner). A long press on plain text stays the iOS text selection. |
| Navigation | A note slides in from the right. Back button and swipe from the left edge both save and close. The header (back, contents, settings) hides when the user scrolls down or types. It shows again when the user scrolls up or is at the top of the note (agreed 2026-12-03). |
| Widget | Agreed 2026-12-05. A home screen widget shows the first lines of one note. The user picks the note in the app: export menu > "Show in Widget" (the same item removes it). A tap on a circle in the widget ticks the item, with the linked checkboxes rule. A tap on other places opens the note in the app. Each widget can show a different note: long press > Edit Widget > Note lists the 30 notes that the app opened last. "Show in Widget" in the app makes all widgets show that note at once, also widgets with a choice (the owner: the other way was too many steps). A new choice in a widget ends that. A widget with no choice and no pin shows the newest note. The widget has the colors and the font of the app theme. Sizes: small, medium, large, extra large. |
| Siri | The owner, 2026-12-10. Four commands for the checkboxes of the note that the widget shows: read the open items, add an item, mark an item as done, remove an item (Siri asks first). They are App Shortcuts, so they are also in the Shortcuts app and in Spotlight with no setup. The app name must be in the sentence (Apple's rule). |
| Conflict | On open and on resume, compare the file on disk with the version loaded. If it changed and there are local edits, show one alert: keep this version / keep the other version / keep both (writes the other as a copy next to the file). |

Conflict note: the owner's answer was "ask the user". The three-button alert is the agent's reading of that answer.

## Scope

P0
- Read and edit markdown.
- GitHub Flavored Markdown renders correctly: TOC, tables, referenced images, links, subscripts, GitHub alerts, Mermaid.
- Live preview as above.
- Conflict alert as above.
- Smooth scroll on large files with many images. Low battery use. Load images lazily and downsample them.
- Follow Apple's Human Interface Guidelines. Use system controls, Dynamic Type, dark mode, VoiceOver labels.

P1 done (2026-12-03): theme picker, live preview toggle, keyboard bar and command panel, list auto-continue, table commands on raw text.

P1 open (keep the door open)
- Themes: colors for alerts, themes in the export.
- Table editor: rendered markdown in the cell that has the cursor (today: raw markdown in that one cell).
- Merge for conflicts. The "keep both" copy is the input for this.
- Plugins. Today a new block type is one `BlockKind` case plus its code in `BlockHost` (`App/Blocks.swift`). Make that a registry when the first plugin comes.

## Rules for agents

- Smallest thing that works. No abstractions for one implementation. Few dependencies.
- Network drives have no version history. Do not rely on `NSFileVersion`. Use modification date plus content hash.
- Never lose user text. Any write path that can overwrite needs the conflict check first.
- Tests: only the necessary ones. Markdown-to-style mapping, conflict detection, list auto-continue. No test suites per function.
- Proof: each finished feature needs a simulator screenshot or video in `proof/`, or a test log. Do not claim "done" without it.
- Build: `xcode-select` points at the command line tools on this Mac. Prefix build commands with `DEVELOPER_DIR=/Applications/Xcode-27.2.0.app/Contents/Developer`.
- Values of this Mac and of the developer account are not in git. They are in `.local.env` (ignored): `DEVELOPMENT_TEAM` (Apple team id), `PHONE` and `IPAD` (device ids). The scripts read the file, and `project.yml` takes the team id from the environment. For `xcodegen generate` by hand: `. ./.local.env` first. Do not write device ids, device names, user names or home folder paths into files that go to git.
- No `Co-Authored-By` line in commit messages (the owner, 2026-12-09; the lines were removed from all old commits that day).
- The Xcode project is generated. Edit `project.yml`, then run `xcodegen generate`. Do not commit `Markdowner.xcodeproj`.

## Commands

- Run in the simulator with a note open: `./run.sh Samples/demo.md`
- Build, install and start on the phone: `./phone.sh`
- Build the App Store package: `./release.sh` (add `upload` to send it to App Store Connect; raise `CURRENT_PROJECT_VERSION` in `project.yml` first)
- Draw the app icons again: `swift tools/icon.swift App/Assets.xcassets/AppIcon.appiconset/icon.png` and `swift tools/icon.swift App/Assets.xcassets/AppIconDark.appiconset/icon.png dark`
- Run the tests: `DEVELOPER_DIR=/Applications/Xcode-27.2.0.app/Contents/Developer xcodebuild -project Markdowner.xcodeproj -scheme Markdowner -destination 'platform=iOS Simulator,name=iPhone 17e' -derivedDataPath build test`
- See the Mac app (a picture of only its window, also when it is behind other windows): `screencapture -x -o -l $(swift tools/macwindow.swift Markdowner) /path/win.png`. This gives no clicks and no keys: for those the owner must turn on computer use for the session. The picture has the pixels of the screen (an external 1x display gives a small picture).
- Debug builds log typing speed with the tag `MDPERF`, and file reads of the sidebar with the tag `MDFILE`.
- Start arguments for `simctl launch <device id> com.maxpaulus.Markdowner ...` (a setting name with a value works too, for example `-textScale 1.4`):
  - `-openPath /path/note.md`: open that note, no file browser (debug builds; not on a Mac).
  - `-exportPath /folder` (with `-openPath`, debug builds): write the HTML, the EPUB, the PDF and `note.png` there. `-copyRich YES`: copy the note as rich text.
  - `-sidebar YES -notesPath /folder`: the sidebar with that folder. `-slowFolder 5` (debug builds): each folder read waits 5 seconds.
  - `-welcomed NO`: the welcome guide as on a first start.
  - `-theme Dracula`. A Custom theme: `-theme Custom -customTheme '<array><integer>…</integer>…</array>'` (13 numbers; the short form `(1,2)` gives text, not numbers, and the app then shows Apple's colors).
  - Trap: a start argument wins over the switch in Settings at each start (`-sidebar YES`, `-readOnly YES`).
  - Trap: a negative number does not work as a start argument. Use `simctl spawn <id> defaults write com.maxpaulus.Markdowner textWeight -float -0.6`.
  - Trap: more than one simulator can run on this Mac, so `simctl ... booted` can go to the wrong one. Use the device id.

## Code map

| File | Job |
|---|---|
| `App/AppDelegate.swift` | App start, Apple file browser, notes folder bookmark, theme override, first start shows the welcome guide. |
| `App/EditorViewController.swift` | Text view, live preview reveal, block overlays, bullets and todo boxes (drawn in `DecoratedFragment`), contents menu, links, keyboard commands, autosave, conflict alert. |
| `App/EditorCommands.swift` | Pure text functions: Enter in lists and tables, all button commands, table commands. No UI. Tested. |
| `App/KeyboardBar.swift` | Bar above the keyboard and the command panel. |
| `App/Highlighter.swift` | Code colors. One generic tokenizer for all languages. |
| `App/Onboarding.swift`, `App/Welcome/` | Welcome guide (5 pages, SwiftUI): first start and "Show Welcome Guide" in Settings. The sample note `Welcome to Markdowner.md` and its picture; `Onboarding.sampleNote()` copies them to the app's Documents folder (On My iPhone > Markdowner) and never overwrites a note that is there. Keep the sample note up to date when a markdown feature changes. |
| `App/Sidebar.swift` | The list of files and folders next to the note (`SidebarController`, `SidebarModel`, search). See "Sidebar" in "How the features work". |
| `App/Settings.swift` | Settings values (UserDefaults) and the settings sheet (SwiftUI), with version and licenses. |
| `App/Licenses.txt`, `App/PrivacyInfo.xcprivacy` | Open source licenses shown in Settings (Mermaid, swift-markdown, swift-cmark, marked, MathJax). Apple privacy file (no data collected, UserDefaults reason CA92.1). |
| `App/MarkdownStyler.swift` | Markdown source to attribute ranges, hideable markers, blocks, headings. Has the fast path for typing (`update`). |
| `App/Blocks.swift` | Table, image, code and Mermaid views. Image downsampling. Mermaid and SVG renderer (hidden web view). Long press menus of the blocks (`TapView.menu`, `menuAction`, `menuPreview`). |
| `App/TableEditor.swift` | The table editor view: grid, one text field over the active cell, row and column handles with menus. Changes only its `TableModel`. `EditorViewController.tableChanged` writes the model back as markdown. |
| `App/Export.swift` | Export: markdown to one HTML file (script in the hidden web view of `Mermaid`: marked, Mermaid, MathJax; script and event attributes of the note are removed), HTML to PDF pages (a second web view with JavaScript off and a print renderer). Also: EPUB (`epub`, with the zip writer `zip`), one long picture (`image`), the clipboard item for rich text (`rich`). |
| `App/Paste.swift` | Paste of formatted text: the script that makes markdown from the HTML of the clipboard. Tested. |
| `App/NoteFile.swift` | Read, write, conflict detection. No UI. |
| `App/Pinned.swift` | The note of the widget (the app and the widget both compile it): copy of the text in the app group, lines for the widget, tick, add and remove of an item (Siri), the waiting changes and `sync` to the real file. Tested. |
| `App/Siri.swift` | The four Siri commands (App Intents), the item entity and the sentences (`TodoShortcuts`). App target only. |
| `Widget/NoteWidget.swift` | The widget (target `MarkdownerWidget`): timeline, view, the intent `TickTodo`. |

How live preview works: the text view always holds the raw markdown. Markers get a 0.1 pt clear font when the cursor is not in their element. Tables, images and diagrams hide their source the same way; the first source line gets the height of the overlay view that sits on top.

## How the features work

All features in this part are released, or are in version 1.6 (in review). The proof pictures are in `proof/`, with numbers in the order of the work. The full history of each feature is in git (`git log -p AGENTS.md`). A "Not checked" list in this part is for version 1.6: no person or agent did that test yet.

### Editor

- Layout: the text view's layout runs after an edit, not during it. After each text or style change call `placeOverlays()` (it does `layoutIfNeeded` first). If not, block views sit at the old position.
- Header: `setNavigationBarHidden` changes the safe area, and that calls `scrollViewDidScroll` again. Hide and show then call each other until the stack is full (crash on the phone). `headerChanging` in `hideHeader` stops that. On a Mac the header does not hide, and the top bar has no Done button while the note has the cursor (`showButtons`; the owner: it looks like a second mode). An edit mode with a pencil button was refused by the owner.
- Jump to a heading (contents menu, link): it measures again after the layout at the new place, up to 4 times, with no animation. TextKit 2 guesses the height of text that is not on screen. A link to a heading jumps 0.1 s after the tap: if not, the text view moves back when the tap ends.
- Circles and dots (`DecoratedFragment`): a checkbox circle is 1.35 times the text size (the kern after the box in `MarkdownStyler` makes the room). A bullet dot is 1.5 times the text size; its middle stays where the middle of a normal dot is. A checkbox line has a gap below it (30 % of the text size, `paragraphSpacing`); a bullet line does not.
- Line gap: `Theme.lineGap`, 10 % of the text size by default. Settings > Colors and Font > Line Gap (0 to 60 %, UserDefaults `lineGap`).
- Code block (`CodeView` in `App/Blocks.swift`): it draws line by line in tiles, because one label stayed empty for a block larger than about 5000 points. The copy button copies the code only, no fence lines.
- Selection in code: the selection highlight of the text view is below the text layer, so an opaque code background hides it. `Look.codeFill` is the code color at 30 % opacity. The fill is drawn on whole pixels: if not, two paragraphs overlap by a part of a pixel and a line shows.
- Viewer for a picture (Quick Look): it opens in a navigation controller. Alone it started black with no buttons. SwiftUI's `.quickLookPreview` did the same.
- Text commands: `EditorCommands.wrap` (bold, italic, strike, code) keeps spaces and line ends at the two ends of the selection outside the marks. `EditorCommands.trim`: a triple tap does not select the markdown marks at the two ends of the paragraph. Tab and Shift-Tab in a list item move it in and out (`EditorCommands.inList`; the two keys are fixed, they are not in `Shortcut.all`).
- A mark key inside an element of that kind removes its marks (the owner, 2026-12-10: no bold inside bold). `EditorCommands.spans` has one pattern for each mark; it also finds `*italic*` and `__bold__`. Tested.
- Checked Items to Bottom: `EditorCommands.sunk` (tested) gives the new line order; `toggleTodo(sink:)` uses it, so the widget and Siri get it through `Pinned.toggled`. Lines nested below an item move with it. An empty line ends a list. Numbered items keep their numbers. Proof: `proof/125`.
- Recent Notes (the owner, 2026-12-10; Shift-Command-O, the contents menu, the palette): `RecentNotes` in `App/Settings.swift` shows `Pinned.notes` (the 30 notes of the widget list) without the open note. Return opens the first one, which is the note before this one. A pick goes through `SceneDelegate.open`, as a tap on the widget. Proof: `proof/126`. Not checked: the Mac, the keys, the sidebar. Not there: the command while no note is open.
- Mac scroll bar: `HoverScroll` in `App/Blocks.swift` draws its own bar for a wide block, only while the pointer is above the block. Apple's bar is off there: it stayed on screen after the pointer left (the switch `showsHorizontalScrollIndicator` and a hidden bar view did not help). The editor's `hovered` also calls `HoverScroll.pointer`, so the bar hides when the scroll view gets no end event. The bar takes no drag. Not checked by the agent (it cannot move the Mac pointer).
- Edits of the app: `write` in `EditorViewController` changes the text storage and registers its own undo step (`registerUndo`). Do not use `textView.replace(_:withText:)`: it goes through the keyboard code, iOS changed text there (`---` to a long dash, straight quotes to curly quotes, also outside the edit range), and the repair gave the undo step of iOS a wrong range (Command-Z after a table change stopped the app on the Mac). Not checked: Command-Z on the Mac, Redo, the commands of the keyboard bar.
- Find: `find(replace:)`. `MDTextView` tells the editor when the bar opens and closes (`onFind`); the editor sets `finding` and calls `rebuild` with live preview off. The search is on the raw markdown. The two find keys work always, also with no cursor and in read only.
- Last note: the editor writes the path to UserDefaults `lastNote` when a note loads. `leave` removes it when the user goes back to the file browser, and sets it to the note below after a link. `SceneDelegate` opens it at the start through the bookmark of `Pinned.url`. The sidebar list does not mark that note.
- A note that needs more than 0.4 s to load shows a spinner.
- Wide windows: the note text is a column of at most 760 points times the text scale, in the middle (`viewDidLayoutSubviews`). Physical keyboard: the bar above the keyboard has a solid background, and the note gets a bottom inset when the bar alone covers it.
- All share sheets go through `share(_:)` in `EditorViewController`, which gives the iPad a place for the sheet.
- Command-click on a link follows it (`tappedText`). On the Mac the pointer is a hand above a link and a checkbox (`hovered`: a `UIHoverGestureRecognizer`, and `NSCursor` through the runtime). If the hand flickers: the text view sets its own pointer again. Not checked: all of it (the agent cannot move the Mac pointer).
- Apple Notes is not in the iOS simulator. The Notes behavior (tables, sidebar) comes from memory, not from a test there.

### Keyboard shortcuts and command palette

- One list: `Shortcut.all` in `App/KeyboardBar.swift`. Text commands work only while the cursor is in the note text. Table commands (`table: true`) work only in a table (`TableEditor.keyCommands` for a cell, and raw table text in the note). App commands (the set `Shortcut.app`: find, find and replace, sidebar, palette, one for each switch in `Shortcut.toggles`) work always in the editor.
- Settings > Keyboard Shortcuts shows the list. The user can change each shortcut (`KeyCatcher` in `App/Settings.swift`, UserDefaults `shortcuts`); "Reset to Defaults" brings the list back. `Shortcut.clean` keeps the exact key name of an arrow key and repairs saved values.
- Palette (`Palette` in `App/Settings.swift`, `showPalette` in the editor; Shift-Command-P and the contents menu): it lists the commands that work now. `EditorCommands.fuzzy` does the filter. Return runs the first hit. No arrow keys.
- The switches (`Settings.toggle`) work only in a note.

### Tables

- When a text view inside the note's text view lets go of the keyboard, UIKit gives the keyboard to the note's text view. `TableEditor.closing` stops that.
- Write the table to the note (`onChange`) before the layout pass (`onLayout`). The layout pass loads the note's table into the view. The wrong order throws the change away.
- `protectTable` in `EditorViewController` refuses note edits that would break the hidden table source.
- Context menus: do not give the text view or the table grid itself as the preview. The rest of the view goes away while the menu is open. `menuPreview` gives a small picture of the item.
- Line break in a cell: a table row is one line in GitHub markdown, so a cell holds `<br>` (also `<br/>`). `TableView.Layout` shows it as a line break; the cell that is edited shows `<br>` as text. Command `.cellBreak` (Option-Return, and a button in the bar of the table editor).
- A drag of a row, a column or a dot near the edge scrolls (rows scroll the note, columns scroll the table; `autoScrollStep`; test note `Samples/big-table.md`).
- Mac: the scroll view of the table takes only direct touches. A mouse drag that starts on a cell selects text in that cell (`dragged`). A right click shows the cell menu always (`cellMenu`; on the iPhone and the iPad only while no keyboard is up); in the cell with the cursor the table commands are below the text commands. A command from the menu ends the cell edit first. A mouse drag from one cell to a different cell selects a block of cells (`cells`, `shade`): Command-C copies it (a tab between cells, a new line between rows), Delete empties it. The table view is the first responder while the block is there.
- Paste into cells (`TableModel.paste`, tested): a tab starts the next cell, a new line starts the next row. One value fills the whole block. More values start at the first cell, and the table gets more rows and columns when it is too small. Where: "Paste" in the long press menu of a cell, "Copy" and "Paste" in the menu of a row or column handle (`block` in `TableEditor`), Command-V on a cell block (Mac), and a normal paste in the cell with the cursor when the text has a tab or a new line. The action has the identifier `.paste`, so iOS does not ask "Allow Paste". Not checked: Command-V, the paste in the cell with the cursor, the Mac, the iPad.
- Not there: a block selection of cells by touch, paste of a markdown table ("Copy Table") into cells.

### Math

- An inline formula: its span has `math` set and its marker is the whole `$...$` text. `StyledDoc.apply` hides the text, gives the first `$` a kern as wide as the picture and the attribute `.mdMath`; `DecoratedFragment` draws the picture on the baseline (`UIImage.baselineOffsetFromBottom`). The picture is black and is drawn with the text color, so one picture serves light and dark. A formula with no picture yet (or with an error) stays raw text.
- Rules for `$...$`: no space inside the two `$`, no digit after the last `$`, no backtick inside (so "$5 and $10" is not a formula). The same pattern is in `MarkdownStyler.inlineMath` and in the script of `Export`: change both.
- A formula in a table cell is a picture too (`MarkdownStyler.render` puts a text attachment in the cell text; `mathImage` comes from `BlockHost`). The cell that is edited shows the formula text.
- Test note: `Samples/math.md`.
- Known gaps: a formula does not break across lines; the circle of a checklist item sits too high when a tall formula is in its line; no formula button on the keyboard bar.

### Pictures

- Add a picture: `pickPhoto`, `pastePicture`, `addPicture` in `EditorViewController`; pure parts `EditorCommands.pictureFolder` and `EditorCommands.picture` (tested).
- A picture in a line with text (`- text: ![](a.png)`) shows below that line. The block has `inline` set and its range is only the picture text. `StyledDoc.apply` hides that text and adds the height to `paragraphSpacing` of the line; `layoutOverlays` puts the view below the last text line (`below` counts the pictures of the same line). `apply` in the editor works on whole lines: if not, the height adds up a second time.
- Sharp pictures (`loadImage`): a picture file with 144 or 216 DPI (a Retina screenshot) shows at half or a third of its pixels. All other pictures get one point for each pixel.
- Mac: macOS shows the iPad app at 77 %, so a picture gets 1 / 0.77 points for each pixel there. `UISupportsTrueScreenSizeOnMac` does not change the 77 % (no effect for a window that can change its size; tried, removed). A picture wider than the text column (760 points = 585 Mac points) is made smaller and is then not fully sharp.
- Cache: `NSCache` can drop an object at once. On the Mac that made a loop (the load was done, the view was made again, the cache was empty, a new load started; the picture showed "Loading image…" for ever). So `BlockHost.keep` also puts a new picture in `fresh`, and `cached` gives it to the first view that asks. To find such a loop: `sample Markdowner 1`.

### Themes

- `Look` in `App/Settings.swift` holds the colors (`Look.color(.text)`). `Look.reload()` reads them again; the window observer in `SceneDelegate` and `rebuild` in the editor call it. `Theme` takes its colors and the font family from there. `SceneDelegate` sets light or dark (`Look.style`) and the tint (accent).
- UserDefaults: `theme` (name), `customTheme` (11 to 13 numbers), `themes` (saved themes: name to numbers), `textWeight` (a `UIFont.Weight` number: -0.6, -0.4, 0, 0.23), `lineGap`. Color 12 is bold, color 13 is code text; a theme with fewer numbers gets the text color for them in `Look.load`.
- Saved themes: "Save Theme…" shows below Custom while the theme is Custom. The same name again writes over that theme. The names of the fixed themes, "Custom" and "System" are refused. Delete: swipe or long press on the row; when that theme is in use its colors become the Custom theme.
- Bold text and inline code in a heading, a quote or a link keep the color of that element (`Ctx.tinted` in `MarkdownStyler`).
- Weight: `Theme.font` uses it for all text that is not bold. A font family from "Other" takes the nearest weight it has (Georgia has no light weight).
- The sample on `ThemePage` is hand-made SwiftUI, not the real editor: change it when the look of a note changes.
- Bars: `Look.paint` makes the top bar opaque with the theme background. The sidebar and its top bar are a little darker (`Look.sidebar`: the background times 0.95, or times 0.82 for a dark background; it is not a color of the theme). The sidebar text and the Settings sheet keep Apple's colors. The icons of the keyboard bar take the text color when the bar is made, so a new theme shows after the note opens again.
- Mac title bar: `Look.paintMacWindows`. An iPad app on a Mac has no API for it, so the code goes to AppKit through the runtime (`NSApplication`, `NSWindow`, `NSColor` by name). The hand pointer uses `NSCursor` the same way. Remove both if Apple's review refuses them.
- Not there: the Bold color, the weight, Code Text and the larger bullet in the widget; the Bold color and the weight in the header cells of a table; Code Text in a table cell; rename of a saved theme; themes in the export.

### Settings

- The sheet has the parts Look, Editing, Notes and Files, Keyboard, About. A switch with a help text is its own section below the header of its part, because one section has only one footer. The Size stepper is on the page Colors and Font (order there: sample, Theme, Font, Colors). Not checked: a tap on the Size stepper, the iPad, the Mac.
- The Sidebar switch works at once: the sheet posts `Settings.closed` when it is gone (`Settings.Host`). `SceneDelegate.applySidebar` saves the open note (`EditorViewController.onLeave` runs in place of the normal way out of `close`), makes the new main screen and opens the same note again. It waits while a different sheet is up. Seen: a short black flash at the change.

### Sidebar (`App/Sidebar.swift`)

- `SidebarController` (a split view) takes the place of the file browser. The list shows the notes folder: folders first, then all files, with the file extension. A folder reads its contents when it opens. A folder cannot be selected (`selectionDisabled`).
- iPhone: `SidebarController` sets `traitOverrides.horizontalSizeClass = .regular`, so the split view does not become one stack, with `preferredSplitBehavior = .overlay`. The sidebar button in the top bar opens and closes the drawer; a tap on a note closes it. With no note to show, the first screen is the list.
- A tap on a note saves the note on screen first (`close` > `leave` > `proceed`). The editor keeps the text clear of the sidebar with the safe area.
- Rows: a file the app cannot open (`Entry.note` is false) is gray and takes no tap; its menu works. A picture (`Entry.picture`) has a photo icon; a tap or "View" shows it in Apple's viewer (`SidebarController.preview`). A note that is only in iCloud is paler and has a cloud mark.
- Changes go through `SidebarModel` (`create`, `rename`; one name question for all; `stamp` goes up after a change and the lists read again). Rename shows the extension, and the user can change it to `.md`, `.markdown` or `.txt`. A rename of the open note, or of a folder that holds it, saves and closes the note first (`guarded`): if not, the autosave writes the old file again.
- Menu of a file and of a folder (`FileActions`): "Show in Files" (`shareddocuments:` address; on the Mac "Show in Finder" through `NSWorkspace` by the runtime) and "Delete" (one question first; an open note in it saves and closes first; `trashItem`, and `removeItem` when the place has no trash). Plus menu: New Note, New Folder, and "Open Note…" for one note from any place (that note is not in the list, and pictures next to it do not load).
- The sidebar has no Settings button (the owner: the header of the note has one). The empty page "No Note" has one.
- Search: `index` reads all names and note texts below the notes folder one time (5000 items and 1 MB a note at most, no text for notes that are only in iCloud, no file coordinator). `find` gives names first (`EditorCommands.fuzzy`, without the extension: `Entry.stem`) and then notes whose text has all the words, with the line of the first word. Notes and folders only. The text search is not fuzzy on purpose: fuzzy on full text gives too many wrong hits.
- Search field (`SearchField`): Apple's `.searchable` on the iPad, a plain `TextField` above the list on the Mac. Apple's search controller crashed the app on the Mac when the owner typed (`_screenBasedFocusUnsupported`, macOS 26.7).
- Loading (`Loading`, `loaded`): a spinner with "Loading…" until the first read of the notes folder or of an open folder is done. A later read shows no spinner: the old rows stay. Not checked: a real network drive, the iPhone drawer, the Mac. Also not checked for the picture viewer: the iPhone drawer, the Mac, a picture on a network drive or in iCloud.
- Network drive: `notes(in:)` reads the folder through `NSFileCoordinator`. On a read error the list shows the error text with "Try Again". iOS cannot list the folders of some NAS drives: all calls give 0 items with no error (a known iOS problem: Apple forum threads 831359 and 666760, Apple's number r.150542999; Apple DTS: no way around it in the app). The Files app, the Apple file browser and macOS can list them. Cause on the server: Samba with `fruit:zero_file_id = yes` (the default since 2022). `fruit:zero_file_id = no` in the share fixed it on the owner's drive. For an empty folder on a network drive the sidebar shows a text that says to turn off Sidebar.
- The welcome guide shows on a first start with the sidebar too (`SidebarController.viewDidAppear`). Its text still says "phone" and "file browser".
- Not there: move, a mark on the open note when it opens from a link or the widget. The widget list keeps the old path after a rename.
- Open question: the owner saw "file not available" on the Mac for a file. The cause is not known (guess: a note that is only in iCloud). Ask for the exact text if it comes again.

### Widget

- Target `MarkdownerWidget` in `project.yml` (bundle id `com.maxpaulus.Markdowner.Widget`, app group `group.com.maxpaulus.Markdowner`). XcodeGen writes `Widget/Info.plist` and the two entitlements files; they are not in git.
- The widget cannot open the user's folders as the app can. So `Pinned.remember` runs each time the editor loads a note: it puts the note first in the group list `notes` (30 at most), keeps a bookmark (`bookmarks`) and a copy of the text (file name = hash of the path). The widget draws the copy.
- A tick changes the copy and returns at once, and goes on a waiting list (path plus line number plus line text). `Pinned.sync` writes the waiting ticks into the real file through `NoteFile`, so the conflict check runs: the widget tries it (`sync(wait: 0)`), and the app does it each time it becomes active, for the notes with waiting ticks and the pinned note (`Pinned.due`). `Pinned.lock` guards the copy and the waiting list, so a tick does not wait for a slow file. A tick whose line is gone is dropped. A line that moved is found by its text when exactly one line has that text.
- The widget is an `AppIntentConfiguration` with the intent `PickNote` (`NoteEntity`, id = file path). The intent is in `App/Pinned.swift`, because both targets need it. A tap opens `markdowner://note?path=…` (`SceneDelegate.open`).
- How the pin wins: `Pinned.pin` asks `WidgetCenter.getCurrentConfigurations` for the choices of the widgets and keeps them in `picks`. `Pinned.note` shows the pinned note while the choice of the widget is in `picks`. A choice that is not there was made after the pin, so it ends the pin (`unpin`).
- Look: the app shares it in `Pinned.look` (`shareLook` in `SceneDelegate`: 11 colors, empty for the System theme; font kind; family). `WidgetLook` in the widget reads it.
- Known gaps: 13 lines at most (5 in the small and medium sizes). A note that left the list of 30 shows "No note yet". Seen in the simulator: the home screen drew the widget one tick late until the page came on screen again, and the first tap after the home screen comes up was lost.

### Siri (`App/Siri.swift`)

- Not released: it comes after version 1.6. Proof: `proof/119` to `124` (the Shortcuts app in the simulator).
- The list is `Pinned.note(nil)`: the note of "Show in Widget", or the newest note.
- A change goes the way of a tick in the widget: `Pinned.change` changes the copy and puts an entry on the waiting list (a fourth value gives the kind: "add", "remove", none for a tick), then `sync` writes the file through `NoteFile`. So a change also works while the file is out of reach; it waits for the app.
- Pure parts in `Pinned` (tested): `added` (below the last checkbox line, or at the end of the note), `removed` (that one line; nested items stay).
- An item is a `TodoEntity`; its id is the item text without the checkbox. `MarkTodo` and `RemoveTodo` have the item in the sentence. Siri knows the item names from `TodoShortcuts.updateAppShortcutParameters()`: after each command and each time the app becomes active.
- "Add" cannot have the text in the first sentence (Apple: no free text in a sentence). Siri asks "What do you want to add?".
- The sentences in `TodoShortcuts` are a contract after a release: add new ones, do not change or remove one.
- Not checked: Siri by voice (the simulator has none), a real phone, a locked phone, a note on a network drive or in iCloud, Spotlight, the iPad, the Mac.
- Not there: untick an item, a list other than the widget note, sentences in other languages.

### Export (`App/Export.swift`)

- All types start from one HTML file that the script in the hidden web view of `Mermaid` makes. PDF: a second web view with JavaScript off and a print renderer (`PDFMaker`).
- EPUB (`Export.epub`): the script gives strict XML (`XMLSerializer`) for one page `note.xhtml` and a contents page `nav.xhtml` (headings of level 1 to 3, a flat list). `Export.zip` writes the zip (tested): the first file `mimetype` with no compression, the others with deflate from `NSData.compressed`. Pictures stay as data in the page. To check a file on the Mac: `unzip -t` and `xmllint --noout`.
- Copy as Image (`Export.image`): the web view of `PDFMaker` gets the height of the page and makes a snapshot, 640 points wide; 16000 points high at most, and a long note gets a less sharp picture (about 16 million pixels). Two traps: `decoding="sync"` on each picture and a wait of 0.5 s after the new height. If not, parts of the picture are empty.
- Copy as Rich Text (`Export.rich`): the HTML and the markdown go on the clipboard (`public.html`, plain text). No RTF.
- Not checked: the EPUB in Apple Books or a different reader app, a paste of the rich text in Mail, Notes or Pages (the look of tables, code, formulas and diagrams there), a paste of the picture, a very long note, the iPad, the Mac.
- Not there: a sign after a copy on the iPad and the Mac (the iPhone gives a short vibration), chapters and a cover in the EPUB, the theme colors.

### Paste of formatted text (`App/Paste.swift`)

- A paste with HTML on the clipboard (a web page, Google Docs, Word) becomes markdown. `MDTextView.paste` gives the HTML to `pasteHTML` in the editor; `Paste.markdown` runs a small script in the hidden page of `Mermaid` (tested: `PasteTests`). Google Docs marks bold with a style, not a tag.
- The plain text goes in when the HTML has no formatting, when it is code from VS Code (a `white-space: pre` box), and when the cursor is in a code block. Shift-Command-V pastes the plain text always (fixed keys, not in `Shortcut.all`).
- A copy inside the app puts only plain text on the clipboard, so a paste of note text does not change.
- Not checked: a real paste (the simulator tool cannot put HTML on the clipboard), Google Docs, Word (its lists come as paragraphs; the script makes one level of `- ` items), the keys, a paste in a table cell (it stays plain).
- Known gap: no escape of markdown characters in the pasted text.

### Mac and other devices

- Mac: the iPad app runs on a Mac with an Apple chip ("Designed for iPad", no Catalyst). Build: `xcodebuild -project Markdowner.xcodeproj ... -destination 'platform=macOS,variant=Designed for iPad' -derivedDataPath build/mac`. To start, the app must sit in a wrapper: `X.app/Wrapper/Markdowner.app` plus the link `X.app/WrappedBundle`. After a new build, make a new wrapper folder: a new `Markdowner.app` copied into the old wrapper did not start ("Launch failed", error 162).
- Rule from the owner: keep iPad and Mac differences organized. `Platform.isMac` (`App/AppDelegate.swift`) is the one test for the Mac. Each difference is its own small type like `SearchField`, not a test in the middle of a view.
- Mac, more: the scroll view of the note takes only direct touches (`allowedTouchTypes`), so a mouse drag selects text. With Sidebar off the file browser is a separate open window; after Cancel the app window was empty, so `BrowserController` shows the buttons "Open Note…" and "Settings" there. `-openPath` does not work on a Mac (sandbox).
- iPhone Duo (simulator only): open and half open are good. Known gap: on the closed Duo the header buttons sit in a column on the right and cover note text.
- Physical iPads: an iPad Air 11-inch (M2), iOS 27.2.1 (its id is `IPAD` in `.local.env`; use `PHONE=<id> ./phone.sh`). A second, old iPad (6th generation, iOS 17.7) is not in `.local.env`; find its id with `xcrun devicectl list devices`.
- Crash logs from the phone: `xcrun devicectl device info files --device <id> --domain-type systemCrashLogs`, then `devicectl device copy from` with the same domain.

### Known gaps

- The back swipe does not follow the finger (it starts when the finger lifts).
- Code colors are simple (keywords, strings, numbers, comments).
- Remote SVG and dark mode colors inside SVG are not checked.
- A numbered list renumbers only on Enter and on indent and outdent (`EditorCommands.renumber`, tested), not on delete and not across empty lines. A moved item gets the next number of its new list or 1, the items below count on, and a list with the same number on each item stays.
- A full restyle of a 1 MB note takes about 1 second on open.

## App Store (state 2026-12-09)

- Support and privacy pages: `../markdowner-support` (same pattern as `little-strokes-support`). Online since 2026-12-03 (GitHub repo `maxpaulus43/markdowner-support`, GitHub Pages): `https://maxpaul.us/markdowner-support/` and `.../privacy.html`.
- App Store Connect: app record `Markdowner: Markdown Notes` (the name `Markdowner` was taken), Apple ID 6842712099, bundle ID `com.maxpaulus.Markdowner`, SKU `markdowner`. Free, all countries. Category Productivity, Utilities. Age rating 4+. Privacy answer "no data collected". Sign-in not required.
- State: versions 1.0 to 1.5 are released. Version 1.6 (build 16) is Waiting for Review since 2026-12-09. The next upload needs `CURRENT_PROJECT_VERSION` 17. `Info.plist` takes its version and build from `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml`.
- Rule: only the owner says when a version goes to review. Ask each time. The owner's plan: after Apple releases a version, the next build gets a new version number and a release text.
- Files in `store/`: `whats-new-<version>.txt` (from 1.2 on), `description-1.5.txt` (the description on the page now; it does not name the exports of 1.6), `review-notes.md` and `review-video.mp4` (the answers and the simulator video for Apple's Guideline 2.1 "Information Needed" on build 4; if Apple asks again, record the video on the real phone), `iphone/` (1206 x 2622, iPhone 17 Pro simulator; Apple refused 1320 x 2868 and the iPhone 17e size), `ipad/` (2064 x 2752, iPad Pro 13-inch (M5) simulator, started with `-textScale 1.4`; no keyboard shots, the iPad simulator keyboard showed a Chinese key), `duo/` (iPhone Duo, open screen, 2853 x 2007). The pictures `iphone/10` to `15`, `ipad/10` to `14` and `duo/` are in the Asset Library of App Store Connect; the owner selects and orders them on the page.
- Traps in App Store Connect:
  - An upload that is refused with "previously approved version [x]" means: Apple approved that version. Raise `MARKETING_VERSION`.
  - A new build needs some minutes before "Add Build" lists it.
  - The What's New field of a new version starts with the text of the last version. Select all and type over it.
  - A build that is taken off the page is back after a reload when the page was not saved.
  - A new build for a version in review: the link "remove this version from review" on the version page (the page then says "Developer Rejected" and can be changed; one time it showed "An error has occurred" and the removal worked). A version in a draft: Draft Submissions > the red button on the item. Then: new build, Save, "Add for Review", "Submit for Review".
- Seen one time and not repeated: after link, back, and the "Cannot Open Note" alert, the editor closed by itself in the simulator. Guards were added in `open(_:)`. Watch for it.
