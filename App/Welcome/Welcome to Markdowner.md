# Welcome to Markdowner

This note shows all that Markdowner can do. It is your note now. Change it, break it, delete it.

To get this note again: **Settings → Show Welcome Guide**.

## Contents

- [How the editor works](#how-the-editor-works)
- [Text styles](#text-styles)
- [Lists](#lists)
- [Checklists](#checklists)
- [Quotes and alerts](#quotes-and-alerts)
- [Code](#code)
- [Tables](#tables)
- [Pictures](#pictures)
- [Diagrams](#diagrams)
- [Math](#math)
- [Add a photo](#add-a-photo)
- [Export](#export)
- [Find and replace](#find-and-replace)
- [Command palette](#command-palette)
- [The keyboard bar](#the-keyboard-bar)
- [Where your notes are](#where-your-notes-are)

The button with the lines at the top right shows the same contents for each note.

## How the editor works

A note is plain markdown text. Markdowner hides the marks and shows the result.

Tap the word **bold** here. The two stars on each side come back. Move the cursor away and they hide again.

A tap on a code block, a picture or a diagram shows its source text. A table stays a table.

If you want to see the raw text all the time, turn off **Live Preview** in Settings. If you only want to read, turn on **Read Only**. Then the pencil at the top starts an edit, and the checkmark stops it.

## Text styles

| You type | You get |
|---|---|
| `**bold**` | **bold** |
| `*italic*` | *italic* |
| `~~strike~~` | ~~strike~~ |
| `` `code` `` | `code` |
| `[a link](https://example.com)` | [a link](https://example.com) |
| `H<sub>2</sub>O` | H<sub>2</sub>O |
| `m<sup>2</sup>` | m<sup>2</sup> |

A line that starts with `#` is a heading. Use `##` and `###` for smaller headings.

### This is a small heading

A link can also go to a heading in the same note, like [back to the contents](#contents), or to a different note in your notes folder, like `[my note](other-note.md)`.

Three dashes on a line make a separator:

---

## Lists

Start a line with `-`, `*` or `+` for a bullet. Start with `1.` for a number.

- Bread
- Cheese
    - Gouda
    - Brie
- Apples

1. Open the note
2. Type
3. Go back. The note saves itself.

Return makes the next item. Return on an empty item ends the list. Return on an empty nested item moves it one level out.

To nest an item, use the **Indent** button. It is in the bar above the keyboard (move the bar sideways) and in the command panel. With a keyboard: Tab and Shift-Tab.

## Checklists

Type `- [ ]` for an open box. Tap a circle to tick it.

- [ ] Pack for the trip
    - [x] Passport
    - [ ] Tickets
    - [ ] Charger
- [x] Water the plants

A tick on "Pack for the trip" ticks all the items below it. When you tick the last item below it, it ticks itself. You can turn this off in Settings (**Linked Checkboxes**).

## Quotes and alerts

> A line that starts with `>` is a quote.

> [!NOTE]
> Useful information.

> [!TIP]
> A helpful hint.

> [!IMPORTANT]
> Something the reader must know.

> [!WARNING]
> Something that needs attention now.

> [!CAUTION]
> Something that can go wrong.

## Code

Three backticks start and end a code block. Write the language after the first three for colors. Long lines do not wrap. Move the block sideways.

```swift
// Markdowner is written in Swift.
func greet(_ name: String, times: Int = 2) -> String {
    return String(repeating: "Hello \(name)! ", count: times) // a long line, so you can move the block sideways
}
```

## Tables

Tap a cell to type. Return goes to the next cell. Return in the last cell adds a row. For a new line inside a cell, write `<br>` (the bar above the keyboard has a button for it).

Tap the handle above a column or left of a row to select it. Drag the handle to move it. Tap the handle again for the menu (add, align, delete). Wide tables move sideways.

| City | Country | Days | Notes |
|:-----|:-------:|-----:|-------|
| Lisbon | Portugal | 4 | Take the **tram 28** |
| Porto | Portugal | 2 | Walk across the bridge |
| Madrid | Spain | 3 | Go to the Prado<br>Eat late |

To make a new table, use the **Table** button in the command panel.

## Pictures

`![text](file.png)` shows a picture that is next to the note. An address from the internet works too. Hold a picture for a menu: view it large, copy, share, delete. A table cell, a code block, a diagram and a link have a menu too.

![A sample picture](welcome-picture.svg)

Pictures in your own folders show after you choose your notes folder in Settings.

## Diagrams

A code block with the language `mermaid` becomes a diagram. This works with no internet.

```mermaid
graph TD
    A[Write a note] --> B{Other device changed it?}
    B -->|No| C[Save]
    B -->|Yes| D[Ask you]
    D --> E[Keep this version]
    D --> F[Keep the other version]
    D --> G[Keep both]
```

## Math

Text between two `$` signs is a formula (LaTeX). In a line of text: $E = mc^2$.

A formula between `$$` lines, or a code block with the language `math`, gets its own line:

$$
x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}
$$

Put the cursor in a formula to change it. This works with no internet.

## Add a photo

Tap the picture button on the bar above the keyboard. Pick a photo. The app saves the photo next to the note and shows it in the note. In Settings you can pick a different folder for new pictures, for example `assets`.

## Export

The share button at the top makes a PDF file, an HTML file or a Markdown file from the note. Then you can save it, print it or send it.

## Find and replace

The button with the lines at the top has **Find in Note** and **Find and Replace**. With a keyboard: Command-F and Option-Command-F. While you search, the note shows its raw text, so you can see each hit.

## Command palette

The button with the lines at the top has **Command Palette**. With a keyboard: Shift-Command-P. Type some letters of a command, then press Return. The list also has the switches of Settings, for example Live Preview and Read Only. Each switch has its own keys (**Settings → Keyboard Shortcuts**).

## The keyboard bar

Tap in the text. A bar shows above the keyboard. It has undo, redo, checkbox, lists, heading, bold and more. Move the bar sideways to see all buttons.

The button with the four squares on the left opens the **command panel**. The panel takes the place of the keyboard. It has all the commands: styles, link, quote, code block, separator, table, date, indent, move line.

When the cursor is in a table, the panel shows table commands (add, move and delete rows and columns, align).

The button on the right hides the keyboard.

## Where your notes are

Your notes are normal `.md` files. They are in your folders, not in the app. Other apps can open them.

- **iCloud Drive**: the notes are on all your Apple devices.
- **On My iPhone**: the notes stay on this phone.
- **Network drive**: in the Files app, tap **…** then **Connect to Server**.

There is no save button. Markdowner saves when you type and when you go back.

If a different device changes a note while you edit it, Markdowner asks which version to keep.
