# Markdowner demo

Text with **bold**, *italic*, ~~strike~~, `inline code` and a [link](https://example.com).
Water is H<sub>2</sub>O. Area is m<sup>2</sup>. Jump to [the table](#big-table).

## Lists

- First item
- Second item with a long line that must wrap to the next line so we can see the hanging indent
  - Nested item
1. Ordered one
2. Ordered two
- [ ] Todo open
- [x] Todo done

## Alerts

> [!NOTE]
> Useful information that users should know.

> [!WARNING]
> Urgent info that needs immediate attention.

> A plain quote.

## Code

```swift
// A long line must not wrap. Scroll the block sideways.
func hello(name: String, count: Int = 3) -> String {
    let text = "hi \(name)" + String(repeating: "!", count: count) // this comment makes the line very long
    return text
}
```

---

## Big table

| Name | Description | Status | Owner | Notes | Extra column |
|:-----|:-----------:|-------:|-------|-------|--------------|
| Alpha | The **first** item | 1 | Max | Some `code` here | more more more |
| Beta | The second item with longer text | 22 | Sam | Nothing | more more more |
| Gamma | Third | 333 | Alex | [link](https://example.com) | more more more |

## Image

![A test picture](pic.png)

![An SVG picture](shape.svg)

## Diagram

```mermaid
graph LR
    A[Phone] --> B{Changed?}
    B -->|Yes| C[Ask user]
    B -->|No| D[Save]
    C --> E[Keep this]
    C --> F[Keep other]
    C --> G[Keep both]
```

The end.
