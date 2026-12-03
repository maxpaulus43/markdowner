// Draws the app icon from the owner's sketch: a hand-written M with a tail, and <-> next to it.
// Usage: swift tools/icon.swift App/Assets.xcassets/AppIcon.appiconset/icon.png [dark]
import AppKit
let n: CGFloat = 1024, dark = CommandLine.arguments.count > 2
let ctx = CGContext(data: nil, width: Int(n), height: Int(n), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
ctx.translateBy(x: 0, y: n); ctx.scaleBy(x: 1, y: -1) // y goes down
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
func c(_ hex: Int) -> NSColor { NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1) }
func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: y) }

NSGradient(colors: (dark ? [0x2c2c31, 0x121214] : [0xffffff, 0xf1efe9]).map(c))!.draw(in: NSRect(x: 0, y: 0, width: n, height: n), angle: 90)
ctx.translateBy(x: -52, y: -6) // put the drawing in the middle

// The M: up, down to the middle, up, down, and a tail that curls up to the right.
let m = NSBezierPath()
m.move(to: p(236, 736))
m.curve(to: p(338, 290), controlPoint1: p(262, 600), controlPoint2: p(306, 410))
m.curve(to: p(478, 612), controlPoint1: p(366, 400), controlPoint2: p(430, 540))
m.curve(to: p(606, 290), controlPoint1: p(520, 524), controlPoint2: p(574, 392))
m.curve(to: p(674, 704), controlPoint1: p(616, 440), controlPoint2: p(622, 640))
m.curve(to: p(812, 668), controlPoint1: p(716, 756), controlPoint2: p(786, 734))
m.lineWidth = 58; m.lineCapStyle = .round; m.lineJoinStyle = .round
c(dark ? 0xf5f5f7 : 0x18181a).setStroke(); m.stroke()

// <-> to the right of the M.
let code = NSBezierPath()
code.move(to: p(790, 470)); code.line(to: p(734, 516)); code.line(to: p(790, 562))
code.move(to: p(822, 516)); code.line(to: p(842, 516))
code.move(to: p(874, 470)); code.line(to: p(930, 516)); code.line(to: p(874, 562))
code.lineWidth = 32; code.lineCapStyle = .round; code.lineJoinStyle = .round
c(dark ? 0x5b9dff : 0x2f6fe4).setStroke(); code.stroke()

NSGraphicsContext.current?.flushGraphics()
try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
