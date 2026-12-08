import CoreGraphics
import Foundation
// Prints the id of the largest normal window of an app. Usage: swift win.swift <part of the app name>
let name = CommandLine.arguments.dropFirst().first ?? ""
let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []
var best = (0, 0.0)
for w in list where (w[kCGWindowOwnerName as String] as? String ?? "").contains(name) && (w[kCGWindowLayer as String] as? Int) == 0 {
    let b = w[kCGWindowBounds as String] as? [String: Double] ?? [:]
    let area = (b["Width"] ?? 0) * (b["Height"] ?? 0)
    if (b["Height"] ?? 0) > 100, (b["Height"] ?? 0) != (b["Width"] ?? 0), area > best.1 { best = (w[kCGWindowNumber as String] as? Int ?? 0, area) }
}
print(best.0)
