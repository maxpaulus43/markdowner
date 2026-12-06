# Markdowner

A markdown editor for iPhone and iPad with live preview on one surface. You type markdown, and the note looks finished at once. The marks hide when the cursor leaves and come back when it returns.

Your notes are plain `.md` files in your own folders (Files app, iCloud Drive, a network drive). No account. No tracking.

[Markdowner on the App Store](https://apps.apple.com/app/id6842712099) · [Support](https://maxpaul.us/markdowner-support/)

<p>
  <img src="store/iphone/1-note.png" width="200" alt="A note">
  <img src="store/iphone/8-math.png" width="200" alt="Math">
  <img src="store/iphone/6-table-column-menu.png" width="200" alt="Table editor">
  <img src="store/iphone/4-dark.png" width="200" alt="Dark mode">
</p>

## Features

- Live preview: headings, bold, italic, links, quotes, lists, task boxes
- GitHub Flavored Markdown: tables with a table editor, code blocks with colors, alerts, subscript and superscript
- Mermaid diagrams and LaTeX math, drawn on the device, also offline
- Pictures from the note's folder; add a photo from the library or paste one
- Export to PDF, HTML or Markdown
- Bar above the keyboard, command panel, keyboard shortcuts for a hardware keyboard
- Autosave, with a warning when the file changed in another place
- Home screen widgets: each shows a note in your theme; tick its task boxes from the home screen
- Themes (Solarized, Catppuccin, Nord, Dracula, Tokyo Night) and your own colors and font; text size, read only mode

## Build

You need Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen). The Xcode project is generated from `project.yml`.

Make a file `.local.env` (it is not in git) with your Apple team id, and the device id if you use `./phone.sh`:

```sh
export DEVELOPMENT_TEAM=YOURTEAMID
PHONE=your-device-id
```

```sh
. ./.local.env
xcodegen generate
open Markdowner.xcodeproj
```

Scripts:

- `./run.sh Samples/demo.md`: build and open a note in the simulator
- `./phone.sh`: build, install and start on a phone
- `./release.sh`: build the App Store package

Run the tests:

```sh
xcodebuild -project Markdowner.xcodeproj -scheme Markdowner -destination 'platform=iOS Simulator,name=iPhone 17e' test
```

## How it works

The editor is a native `UITextView` with TextKit 2. The text view always holds the raw markdown. Markdown marks get a tiny clear font when the cursor is not in their element. Tables, pictures, diagrams and formulas are views that sit on top of their hidden source.

`AGENTS.md` has the design decisions, the code map and the lessons learned.

## Open source parts

swift-markdown, swift-cmark, Mermaid, MathJax and marked. See `App/Licenses.txt`.
