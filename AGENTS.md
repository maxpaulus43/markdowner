# Markdowner

An iOS markdown editor. It started as a personal app. Since 2026-12-03 the goal is an App Store release. Design model: typora.io (one surface, live preview).

## Decisions (agreed 2026-12-03)

| Topic | Decision |
|---|---|
| Platform | iPhone and iPad (iPad added 2026-12-04, `TARGETED_DEVICE_FAMILY` "1,2"; before: iPhone only). Newest iOS only. Native Swift. Paid Apple Developer account. |
| Home screen | Apple document browser (`UIDocumentBrowserViewController` / `DocumentGroup`). Do not build a file list. |
| Folder access | The user picks the notes folder one time (folder picker, security-scoped bookmark). Reason: the browser gives access to one file only, and referenced images need the folder. |
| Storage priority | 1. Network drive (SMB through Files). 2. iCloud Drive. Google Drive: skipped for now. |
| Editor | Native `UITextView` with TextKit 2. No web view for text. |
| Live preview | Markdown marks hide when the cursor leaves the element. They show again when the cursor returns. |
| Images, Mermaid, code blocks | Render as embedded block views. Wide blocks scroll sideways. A block becomes raw text when the cursor enters it. |
| Tables | Table editor (model: Apple Notes), agreed 2026-12-03. The table never becomes raw text. Tap a cell to type. Return goes to the next cell and adds a row after the last cell. A tap on the handle above a column or left of a row selects it. The dots on the border make the selection larger (many rows or many columns). A drag on the handle moves the selection. A second tap on the handle opens the menu (add, align, delete). The first row is always the header. Settings toggle "Table Editor", default on. Off = raw text when the cursor enters, as the other blocks. |
| Mermaid | Bundled `mermaid.js` in an offscreen `WKWebView`, rendered to an image. Must work offline. |
| Math | LaTeX (agreed 2026-12-04). `$...$` in a line of text, `$$...$$` as a paragraph and a code block with the language `math`. Bundled MathJax (`App/mathjax-tex-svg.js`, SVG output) in the same hidden web view, rendered to a picture. Must work offline. The formula becomes raw text when the cursor enters it. |
| Export | Share button in the header with a menu: PDF, HTML, Markdown (agreed 2026-12-04). The file goes to Apple's share sheet (save, print, send). The HTML is one file: local pictures, diagrams and formulas are inside it. The PDF has pages (US Letter in a US region, A4 in the others). Bundled marked (`App/marked.min.js`) makes the HTML. |
| Add a picture | Agreed 2026-12-04 (model: Typora). Photo button on the keyboard bar and in the command panel opens Apple's photo picker (`PHPickerViewController`, no photo permission). Paste of a picture works too. The app saves the file and writes `![](path)` in its own paragraph. Settings "New Pictures": next to the note (default), `assets`, `<note name>.assets`, or a folder name the user types; all are relative to the note's folder. A PNG stays a PNG. All other types become a JPEG (longest side 2048 pixels, no location data). File name `IMG-yyyyMMdd-HHmmss`. The app never writes over a file. No camera and no upload to a server. |
| Save | Autosave. No save button. |
| Lists | `-`, `*`, `+` always show as a bullet. `- [ ]` always shows as a circle; a tap ticks it. Enter continues a list; Enter on an empty item ends it; Enter on an empty nested item moves it one level out (agreed 2026-12-03). Linked checkboxes (Settings toggle, default on): a tick on an item ticks all boxes nested below it; a box with nested boxes is ticked only when all of them are ticked. |
| Keyboard | Bar above the keyboard plus a command panel that takes the place of the keyboard (model: Bear). In a table the panel shows table commands. The commands change the raw table text. |
| Settings | One sheet (gear button in the browser and in the editor): theme (same as phone / light / dark), app icon (light is the default, dark is the other choice), font, text size, live preview on/off, table editor on/off, read only on/off (default off; no keyboard, no edits, no raw text, tables as plain views, select and copy work; agreed 2026-12-03), linked checkboxes on/off, notes folder. |
| Long press menus | Apple context menu (agreed 2026-12-04). Table cell (only while no keyboard is up): copy cell, copy table, add row above / below, add column before / after, delete row, delete column, delete table. Code block: copy code, copy as markdown, delete. Picture and diagram: view, copy picture, share, delete; a diagram also has "Edit Source". Link (only while no keyboard is up): open, copy link, share, edit link. Read only: no delete and no edit items. No menu on a checkbox or a heading (refused by the owner). A long press on plain text stays the iOS text selection. |
| Navigation | A note slides in from the right. Back button and swipe from the left edge both save and close. The header (back, contents, settings) hides when the user scrolls down or types. It shows again when the user scrolls up or is at the top of the note (agreed 2026-12-03). |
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
- Color themes (today: light / dark / font / size only).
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
- The Xcode project is generated. Edit `project.yml`, then run `xcodegen generate`. Do not commit `Markdowner.xcodeproj`.

## Commands

- Run in the simulator with a note open: `./run.sh Samples/demo.md`
- Build, install and start on the phone: `./phone.sh`
- Build the App Store package: `./release.sh` (add `upload` to send it to App Store Connect; raise `CURRENT_PROJECT_VERSION` in `project.yml` first)
- Draw the app icons again: `swift tools/icon.swift App/Assets.xcassets/AppIcon.appiconset/icon.png` and `swift tools/icon.swift App/Assets.xcassets/AppIconDark.appiconset/icon.png dark`
- Run the tests: `DEVELOPER_DIR=/Applications/Xcode-27.2.0.app/Contents/Developer xcodebuild -project Markdowner.xcodeproj -scheme Markdowner -destination 'platform=iOS Simulator,name=iPhone 17e' -derivedDataPath build test`
- Debug builds accept `-openPath /path/note.md` to skip the file browser. Debug builds log typing speed with the tag `MDPERF`.

## Code map

| File | Job |
|---|---|
| `App/AppDelegate.swift` | App start, Apple file browser, notes folder bookmark, theme override, first start shows the welcome guide. |
| `App/EditorViewController.swift` | Text view, live preview reveal, block overlays, bullets and todo boxes (drawn in `DecoratedFragment`), contents menu, links, keyboard commands, autosave, conflict alert. |
| `App/EditorCommands.swift` | Pure text functions: Enter in lists and tables, all button commands, table commands. No UI. Tested. |
| `App/KeyboardBar.swift` | Bar above the keyboard and the command panel. |
| `App/Highlighter.swift` | Code colors. One generic tokenizer for all languages. |
| `App/Onboarding.swift`, `App/Welcome/` | Welcome guide (5 pages, SwiftUI): first start and "Show Welcome Guide" in Settings. The sample note `Welcome to Markdowner.md` and its picture; `Onboarding.sampleNote()` copies them to the app's Documents folder (On My iPhone > Markdowner) and never overwrites a note that is there. Keep the sample note up to date when a markdown feature changes. |
| `App/Settings.swift` | Settings values (UserDefaults) and the settings sheet (SwiftUI), with version and licenses. |
| `App/Licenses.txt`, `App/PrivacyInfo.xcprivacy` | Open source licenses shown in Settings (Mermaid, swift-markdown, swift-cmark, marked, MathJax). Apple privacy file (no data collected, UserDefaults reason CA92.1). |
| `App/MarkdownStyler.swift` | Markdown source to attribute ranges, hideable markers, blocks, headings. Has the fast path for typing (`update`). |
| `App/Blocks.swift` | Table, image, code and Mermaid views. Image downsampling. Mermaid and SVG renderer (hidden web view). Long press menus of the blocks (`TapView.menu`, `menuAction`, `menuPreview`). |
| `App/TableEditor.swift` | The table editor view: grid, one text field over the active cell, row and column handles with menus. Changes only its `TableModel`. `EditorViewController.tableChanged` writes the model back as markdown. |
| `App/Export.swift` | Export: markdown to one HTML file (script in the hidden web view of `Mermaid`: marked, Mermaid, MathJax; script and event attributes of the note are removed), HTML to PDF pages (a second web view with JavaScript off and a print renderer). |
| `App/NoteFile.swift` | Read, write, conflict detection. No UI. |

How live preview works: the text view always holds the raw markdown. Markers get a 0.1 pt clear font when the cursor is not in their element. Tables, images and diagrams hide their source the same way; the first source line gets the height of the overlay view that sits on top.

## Status (2026-12-03)

Done and checked in the simulator (see `proof/`): reading, live preview, typing, tables with side scroll, local images, SVG images, Mermaid (light and dark), alerts, sub and superscript, contents menu, autosave, conflict alert with "keep both", dark mode, code colors and code side scroll, bullets, todo boxes with tap, separator, Enter continues lists, keyboard bar, command panel (text and table), settings sheet with theme picker, long press on an image opens Apple's viewer, swipe from the left edge goes back, 24 unit tests, table editor (cells, Return, menus, table in a list item, new table from the panel, toggle off, dark mode, select and move many rows or columns, delete many; proof 22 to 29). A drag of a row, a column or a dot near the edge scrolls (rows scroll the note, columns scroll the table; `autoScrollStep` in `TableEditor`, proof 44, 45, `Samples/big-table.md`). Header hides on scroll down and on typing (proof 30, 31). App Store work (proof 32 to 38): a link to another note opens it and back returns, numbered items below a new item go up by one, alert for a file that is not text, first start alert, licenses screen, app icon. App icon choice in Settings (light or dark, proof 38). Round checkboxes and linked checkboxes (proof 39, `Samples/checklist.md`). Read Only setting (proof 40). Welcome guide and sample note (proof 41, 42; agreed 2026-12-03); to see the guide as on a first start in the simulator, add `-welcomed NO` to `simctl launch`. Line gap `Theme.lineGap` = 10 % of the text size. A link to a heading now jumps 0.1 s after the tap (before, the text view moved back when the tap ended). The jump to a heading (contents menu, link) measures again after the layout at the new place, up to 4 times, with no animation: TextKit 2 guesses the height of text that is not on screen, and the guess was wrong at 120 % text size (proof 43). A code block draws line by line in tiles (`CodeView` in `App/Blocks.swift`): one label stayed empty for a block larger than about 5000 points (a note that is one large JSON block, proof 46). Each code block has a copy button (code only, no fence lines; proof 47). Long press menus on a table cell, a code block, a picture, a diagram and a link (proof 53 to 57; checked in the simulator: the menus, Edit Link, Add Row Below, View, Delete Code Block, Edit Source; not checked: the copy items, Share, read only). They replace the long press that opened the viewer. The viewer opens in a navigation controller: alone it started black with no buttons (proof 48). A triple tap does not select the markdown marks at the two ends of the paragraph (`EditorCommands.trim`, tested; not checked in the simulator, the tool cannot triple tap). A 3.9 MB note and an empty note open. `./release.sh` builds the archive; no upload was done. Apple Notes is not in the iOS simulator, so the Notes behavior comes from memory, not from a test there.

iPad and iPhone Duo (2026-12-04, simulator only): the app builds for iPad and fills the iPad screen (proof 53). On the iPhone Duo simulator, open and half open are good (proof 51, 52). Known gap: on the closed Duo the header buttons sit in a column on the right and cover note text (proof 50). The iPad needs a full test (table editor, Settings, keyboard, landscape, small window) and App Store Connect needs iPad screenshots before an upload with iPad. Apple does not let an app drop iPad after a release with it. Physical iPads: an iPad Air 11-inch (M2), iOS 27.2.1 (its id is `IPAD` in `.local.env`; use `PHONE=<id> ./phone.sh`). A second, old iPad (6th generation, iOS 17.7) is too old: the app needs iOS 27.

Physical keyboard (2026-12-04): the bar above the keyboard has a solid background, and the note gets a bottom inset when the bar alone covers it (`viewDidLayoutSubviews` in `EditorViewController`; proof 54, the owner checked it on an iPad). Shortcuts: one list, `Shortcut.all` in `App/KeyboardBar.swift`. `EditorViewController.keyCommands` makes the key commands from it (only while the cursor is in the note text, not in a table cell) and Settings > Keyboard Shortcuts shows it (proof 55). The list has text shortcuts and table shortcuts (`table: true`; they work only in a table: `TableEditor.keyCommands` for a cell, and raw table text in the note). The user can change each shortcut in Settings (tap a command, press the new keys; `KeyCatcher` in `App/Settings.swift`; saved in UserDefaults `shortcuts`) and "Reset to Defaults" brings the list back (proof 56, 57). Not checked in the simulator, the tool cannot press Command or Tab: the key presses themselves and the capture of new keys. Check both on an iPad with a keyboard.

Line break in a table cell (2026-12-04, agreed with the owner): a table row is one line in GitHub markdown, so a cell holds `<br>` for a new line (also `<br/>`). `TableView.Layout` shows it as a line break; the cell that is edited shows `<br>` as text. Command `.cellBreak` writes it: button in the bar of the table editor, shortcut Option-Return (proof 58, tested). Fixed the same day: a changed shortcut with an arrow key showed "UIKEYINPUTRIGHTARROW" and did not work (`Shortcut.clean` keeps the exact key name and repairs saved values).

Math and export (2026-12-04): formulas in a line of text, as a block and from a `math` code block (proof 59, 62; `Samples/math.md`; tested). How an inline formula works: its span has `math` set and its marker is the whole `$...$` text. `StyledDoc.apply` hides the text, gives the first `$` a kern as wide as the picture and the attribute `.mdMath`; `DecoratedFragment` draws the picture on the baseline (`UIImage.baselineOffsetFromBottom`). The picture is black and is drawn with the text color, so one picture serves light and dark. A formula with no picture yet (or with an error MathJax cannot draw) stays raw text. Rules: no space inside the two `$`, no digit after the last `$`, no backtick inside (so "$5 and $10" is not a formula); the same pattern is in `MarkdownStyler.inlineMath` and in the script of `Export`. A formula in a table cell is a picture too (`MarkdownStyler.render` puts a text attachment in the cell text; `mathImage` of the styler comes from `BlockHost`; the cell that is edited shows the formula text). Known gaps: a formula does not break across lines; the circle of a checklist item sits too high when a tall formula is in its line; no formula button on the keyboard bar. Export (proof 60, 61, 63, 64): checked in the simulator: the HTML text, the PDF pages (pictures, diagram, formulas, alerts, checkboxes), the menu and the share sheet. Not checked: Save to Files and Print from the sheet, the share sheet on an iPad, a note with pictures on a network drive, a very large note. Debug builds accept `-exportPath /folder` (with `-openPath`): they write the HTML and the PDF there. All share sheets now go through `share(_:)` in `EditorViewController`, which gives the iPad a place for the sheet.

Add a picture (2026-12-04): `pickPhoto`, `pastePicture`, `addPicture` in `EditorViewController`; pure parts `EditorCommands.pictureFolder` and `EditorCommands.picture` (tested). Checked in the simulator with the setting `<note name>.assets`: button, picker, file on disk, link with `%20`, picture in the note, Settings menu (proof 65 to 67). Not checked: paste of a picture, the alert "Cannot Save the Picture" (shown when the app cannot write in the note's folder, for example a note outside the notes folder), a network drive, the iPad. Not in build 6.

Mac and wide windows (2026-12-04): the iPad app runs on a Mac with an Apple chip ("Designed for iPad", no Catalyst). The owner checked it on this Mac. The Mac has macOS 26.7 and runs iOS 26 apps only, so the test build used a copy of `project.yml` with iOS 26.0 (`xcodegen generate --spec <copy> --project-root . --project build/macproj`, then `xcodebuild -destination 'platform=macOS,variant=Designed for iPad' INFOPLIST_FILE=$PWD/App/Info.plist -allowProvisioningUpdates`; the app must sit in a wrapper to start: `X.app/Wrapper/Markdowner.app` plus the link `X.app/WrappedBundle`). The App Store version needs macOS 27 on a Mac. On a Mac the file browser is a separate open window; after Cancel the app window was empty, so `BrowserController` shows the buttons "Open Note…" and "Settings" there (`isiOSAppOnMac` only). `-openPath` does not work on a Mac (sandbox). The note text is a column of at most 760 points times the text scale, in the middle of a wide window (`viewDidLayoutSubviews` in `EditorViewController`, proof 65). Not checked on the Mac: a new note, pictures next to a note, the keyboard bar, export.

Not checked yet, needs the real phone: network drive (SMB), iCloud Drive, notes folder bookmark, Quick Look for a picture on a network drive, scroll smoothness and battery on a device.

Known gaps: the back swipe does not follow the finger (it starts when the finger lifts), code colors are simple (keywords, strings, numbers, comments), remote SVG and dark mode colors inside SVG are not checked, a numbered list renumbers only on Enter (not on delete, not across empty lines), a full restyle of a 1 MB note takes about 1 second on open.

Lesson: the text view's layout runs after an edit, not during it. After each text or style change call `placeOverlays()` (it does `layoutIfNeeded` first). If not, block views sit at the old position.

Lesson from the header: `setNavigationBarHidden` changes the safe area, and that calls `scrollViewDidScroll` again. Hide and show then call each other until the stack is full (crash on the phone, 2026-12-03). `headerChanging` in `hideHeader` stops that.

Crash logs from the phone: `xcrun devicectl device info files --device <id> --domain-type systemCrashLogs`, then `devicectl device copy from` with the same domain.

Lessons from the table editor:
- When a text view inside the note's text view lets go of the keyboard, UIKit gives the keyboard to the note's text view. `TableEditor.closing` stops that.
- Write the table to the note (`onChange`) before the layout pass (`onLayout`). The layout pass loads the note's table into the view. The wrong order throws the change away.
- `protectTable` in `EditorViewController` refuses note edits that would break the hidden table source.
- `textView.replace(_:withText:)` goes through the keyboard code. iOS sometimes changed `---` to a long dash there, also with smart dashes off. On 2026-12-04 it also changed text outside the edit range (straight quotes in a code block to curly quotes, a `---` rule to a long dash): keyboard up one time, keyboard down, then a table command. `perform` now compares the whole note with the text it wants and writes the exact text again. Build 4 does not have this fix.
- Context menus: do not give the text view or the table grid itself as the preview. The rest of the view goes away while the menu is open. `menuPreview` gives a small picture of the item.

## App Store (state 2026-12-03)

- Support and privacy pages: `../markdowner-support` (same pattern as `little-strokes-support`). Online since 2026-12-03 (GitHub repo `maxpaulus43/markdowner-support`, GitHub Pages): `https://maxpaul.us/markdowner-support/` and `.../privacy.html`.
- App Store Connect (set up 2026-12-03): app record `Markdowner: Markdown Notes` (the name `Markdowner` was taken), Apple ID 6842712099, bundle ID `com.maxpaulus.Markdowner` (registered), SKU `markdowner`. Filled in: description, keywords, subtitle, support and privacy addresses, category (Productivity, Utilities), age rating 4+, content rights, privacy answer "no data collected" (not published yet). Seven screenshots uploaded (note, table cell, column menu, command panel, table, diagram, dark) (1206 x 2622, from the iPhone 17 Pro simulator; files and their notes are in `store/`; Apple refused 1320 x 2868 and the iPhone 17e size). Price: free, all countries. Build 1.0 (2) uploaded (round and linked checkboxes). Review notes written, sign-in not required, review contact filled in by the owner. Build 1.0 (3) uploaded on 2026-12-03 (read only, welcome guide, sample note, line gap, link fixes). Version 1.0 with build 3 sent for review on 2026-12-03 (status: Waiting for Review; builds 1 and 2 were taken out of review first). Build 3 does not have the fix for the contents jump at large text sizes (proof 43). Build 1.0 (4) uploaded on 2026-12-03 (contents jump fix, table edge scroll, large code blocks, code copy button, long press effect, white viewer, triple tap without marks). Version 1.0 with build 4 sent for review on 2026-12-03 (status: Waiting for Review; build 3 was taken out of review first). Apple rejected build 4 on 2026-12-04 (Guideline 2.1, Information Needed: a screen recording and answers to six questions; not a bug). The answers are in `store/review-notes.md`, the video (from the simulator) is `store/review-video.mp4`; both are in App Review Information. The owner sent build 4 to review again on 2026-12-04. If Apple asks again, record the video on the real phone. Apple approved version 1.0 (build 4): on 2026-12-04 an upload with version 1.0 was refused ("previously approved version [1.0]", train 1.0 closed). App Store Connect shows "1.0 Ready for Distribution" (seen 2026-12-04). Version 1.1 build 5 uploaded on 2026-12-04; it is not sent for review, and it has the iPad setting (`TARGETED_DEVICE_FAMILY` "1,2") that was in `project.yml` at build time. It was uploaded on 2026-12-04 (name for a new note, long press menus, the fix for text that iOS changed in `replace`). `Info.plist` now takes its version and build from `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` in `project.yml` (before, the version was a fixed 1.0). Build 6 (version 1.1; math, export, iPad) was made on 2026-12-04. New screenshots (2026-12-04): `store/iphone/` (9 files, 1206 x 2622, iPhone 17 Pro simulator) and `store/ipad/` (7 files, 2064 x 2752, iPad Pro 13-inch (M5) simulator, started with `-textScale 1.4`; no keyboard shots, the iPad simulator keyboard showed a Chinese key). The note for the math and export shots is `store/Physics class.md`. Build 6 uploaded on 2026-12-04. App Store Connect version 1.1 made on 2026-12-04 (status: Prepare for Submission): new description (iPad, math, export, shortcuts, long press menus), What's New text, keywords `markdown,editor,md,gfm,mermaid,tables,latex,math,pdf,export,files,smb,nas,icloud,preview,todo,code`, 9 iPhone and 7 iPad screenshots, build 6 selected, saved. Not sent for review: the owner checks the page and presses Add for Review. The review video is not attached to 1.1. The next upload needs `CURRENT_PROJECT_VERSION` 7.
- Still the owner's job: test on the phone (list above), create the app in App Store Connect, store text, screenshots, TestFlight, submit.
- Seen one time and not repeated: after link, back, and the "Cannot Open Note" alert, the editor closed by itself in the simulator. Guards were added in `open(_:)`. Watch for it.

## Open risks (check early, report with proof)

- A bookmark to a folder on a network drive can break when the drive disconnects. Then ask the user to pick the folder again.
- A file URL from the document browser must fall inside the bookmarked folder for images to load. Verify on a real SMB share.
- TextKit 2 with many embedded views on a large file. Measure before optimizing.
