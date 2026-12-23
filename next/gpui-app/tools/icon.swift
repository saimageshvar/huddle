// icon.swift <out.png>: draws the 1024px app icon — concentric "listening" rings on indigo.
import AppKit
let s: CGFloat = 1024
let img = NSImage(size: NSSize(width: s, height: s))
img.lockFocus()
let r = NSRect(x: 100, y: 100, width: 824, height: 824)
NSColor(srgbRed: 0.36, green: 0.35, blue: 0.84, alpha: 1).setFill()
NSBezierPath(roundedRect: r, xRadius: 185, yRadius: 185).fill()
let c = NSPoint(x: s / 2, y: s / 2)
for (rad, a, w) in [(300.0, 0.28, 18.0), (210.0, 0.55, 18.0)] {
  NSColor(white: 1, alpha: a).setStroke()
  let p = NSBezierPath(ovalIn: NSRect(x: c.x - rad, y: c.y - rad, width: rad * 2, height: rad * 2)); p.lineWidth = w; p.stroke()
}
NSColor.white.setFill()
NSBezierPath(ovalIn: NSRect(x: c.x - 110, y: c.y - 110, width: 220, height: 220)).fill()
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
