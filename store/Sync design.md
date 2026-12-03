# Sync design

How the app saves a note.

```mermaid
graph TD
    A[Edit] --> B{Changed on disk?}
    B -->|No| C[Save]
    B -->|Yes| D[Ask]
```

## Code

```swift
func save(_ note: Note) throws {
    guard note.isDirty else { return }
    try note.text.write(to: note.url)
}
```

- Works **offline**
- No account
