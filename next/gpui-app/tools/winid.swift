// winid <pid> [--bounds]: prints the CGWindowID (or "x y w h") of that process's largest on-screen window.
import CoreGraphics
import Foundation
let pid = Int32(CommandLine.arguments[1])!
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as! [[String: Any]]
let mine = list.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
let best = mine.max { a, b in
  let ra = a[kCGWindowBounds as String] as! [String: CGFloat], rb = b[kCGWindowBounds as String] as! [String: CGFloat]
  return ra["Width"]! * ra["Height"]! < rb["Width"]! * rb["Height"]!
}
guard let w = best else { exit(1) }
if CommandLine.arguments.contains("--bounds") {
  let b = w[kCGWindowBounds as String] as! [String: CGFloat]
  print(Int(b["X"]!), Int(b["Y"]!), Int(b["Width"]!), Int(b["Height"]!))
} else { print(w[kCGWindowNumber as String]!) }
