# Markdowner

A personal iOS markdown editor. One user (the owner). Design model: typora.io (one surface, live preview).

## Decisions (agreed 2026-12-03)

| Topic | Decision |
|---|---|
| Platform | iPhone only. Newest iOS only. Native Swift. Paid Apple Developer account. |
| Home screen | Apple document browser (`UIDocumentBrowserViewController` / `DocumentGroup`). Do not build a file list. |
| Folder access | The user picks the notes folder one time (folder picker, security-scoped bookmark). Reason: the browser gives access to one file only, and referenced images need the folder. |
| Storage priority | 1. Network drive (SMB through Files). 2. iCloud Drive. Google Drive: skipped for now. |
| Editor | Native `UITextView` with TextKit 2. No web view for text. |
| Live preview | Markdown marks hide when the cursor leaves the element. They show again when the cursor returns. |
| Tables, images, Mermaid, alerts | Render as embedded block views. Wide blocks scroll sideways. A block becomes raw text when the cursor enters it. |
| Mermaid | Bundled `mermaid.js` in an offscreen `WKWebView`, rendered to an image. Must work offline. |
| Save | Autosave. No save button. |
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

P1 (do not build before P0 works; keep the door open)
- Themes.
- Toggle for live preview (off = raw text).
- Keyboard toolbar with markdown buttons and a dismiss button (model: Bear). Auto-continue lists (ordered, unordered, todo).
- Edit tables as a grid.
- Merge for conflicts. The "keep both" copy is the input for this.
- Plugins. Today a new block type is one `BlockKind` case plus its code in `BlockHost` (`App/Blocks.swift`). Make that a registry when the first plugin comes.

## Rules for agents

- Smallest thing that works. No abstractions for one implementation. Few dependencies.
- Network drives have no version history. Do not rely on `NSFileVersion`. Use modification date plus content hash.
- Never lose user text. Any write path that can overwrite needs the conflict check first.
- Tests: only the necessary ones. Markdown-to-style mapping, conflict detection, list auto-continue. No test suites per function.
- Proof: each finished feature needs a simulator screenshot or video in `proof/`, or a test log. Do not claim "done" without it.
- Build: `xcode-select` points at the command line tools on this Mac. Prefix build commands with `DEVELOPER_DIR=/Applications/Xcode-27.2.0.app/Contents/Developer`.
- The Xcode project is generated. Edit `project.yml`, then run `xcodegen generate`. Do not commit `Markdowner.xcodeproj`.

## Commands

- Run in the simulator with a note open: `./run.sh Samples/demo.md`
- Build, install and start on the phone: `./phone.sh`
- Run the tests: `DEVELOPER_DIR=/Applications/Xcode-27.2.0.app/Contents/Developer xcodebuild -project Markdowner.xcodeproj -scheme Markdowner -destination 'platform=iOS Simulator,name=iPhone 17e' -derivedDataPath build test`
- Debug builds accept `-openPath /path/note.md` to skip the file browser. Debug builds log typing speed with the tag `MDPERF`.

## Code map

| File | Job |
|---|---|
| `App/AppDelegate.swift` | App start, Apple file browser, notes folder bookmark. |
| `App/EditorViewController.swift` | Text view, live preview reveal, block overlays, contents menu, links, autosave, conflict alert. |
| `App/MarkdownStyler.swift` | Markdown source to attribute ranges, hideable markers, blocks, headings. Has the fast path for typing (`update`). |
| `App/Blocks.swift` | Table, image and Mermaid views. Image downsampling. Mermaid renderer. |
| `App/NoteFile.swift` | Read, write, conflict detection. No UI. |

How live preview works: the text view always holds the raw markdown. Markers get a 0.1 pt clear font when the cursor is not in their element. Tables, images and diagrams hide their source the same way; the first source line gets the height of the overlay view that sits on top.

## Status (2026-12-03)

Done and checked in the simulator (see `proof/`): reading, live preview, typing, tables with side scroll, local images, Mermaid (light and dark), alerts, sub and superscript, contents menu, autosave, conflict alert with "keep both", dark mode, 13 unit tests.

Not checked yet, needs the real phone: network drive (SMB), iCloud Drive, notes folder bookmark, scroll smoothness and battery on a device.

Known gaps: no tap on todo boxes, no syntax colors in code, HTML `<img>` tags and SVG images do not render, relative links to other notes do not open, a full restyle of a 1 MB note takes about 1 second on open.

## Open risks (check early, report with proof)

- A bookmark to a folder on a network drive can break when the drive disconnects. Then ask the user to pick the folder again.
- A file URL from the document browser must fall inside the bookmarked folder for images to load. Verify on a real SMB share.
- TextKit 2 with many embedded views on a large file. Measure before optimizing.
