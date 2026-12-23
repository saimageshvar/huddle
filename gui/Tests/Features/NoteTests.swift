import SwiftUI

/// The note is in view without scrolling, even in the smallest pane, and takes the caret.
func testNote() {
    let store = Store()
    let (c, _) = openCall(store)
    c.select(0, 0)
    let size = CGSize(width: 320, height: 460)
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let h = NSHostingView(rootView: QuestionColumn(store: store, call: c, i: 0, width: size.width).frame(width: size.width, height: size.height))
    w.contentView = h
    wait(0.4)
    c.openNote(0); wait(0.3)
    guard let f = AppDelegate.field("q0.note", in: h) else { expect(false, "the note is there"); return }
    let r = f.convert(f.bounds, to: h)
    expect(h.bounds.contains(r) && f.visibleRect.height >= f.bounds.height - 1, "the whole note is in view: \(r)")
    expect(r.width >= 100, "with room to type: \(Int(r.width))")
    expect(w.makeFirstResponder(f) && w.firstResponder === f, "and takes the caret")
    w.contentView = nil
}
