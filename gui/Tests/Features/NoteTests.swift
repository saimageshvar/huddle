import SwiftUI

/// Add note on an option brings the note box into view.
func testNote() {
    let store = Store()
    let (c, _) = openCall(store)
    c.select(0, 0)
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 320), styleMask: [.borderless], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let h = NSHostingView(rootView: QuestionView(call: c, i: 0).frame(width: 420, height: 320))
    w.contentView = h
    wait(0.4)
    func scroller(_ v: NSView) -> NSScrollView? { (v as? NSScrollView).flatMap { $0.documentView is NSTextView ? nil : $0 } ?? v.subviews.lazy.compactMap(scroller).first }
    guard let s = scroller(h) else { expect(false, "the question scrolls"); return }
    let before = s.documentVisibleRect.origin.y
    expect(s.documentVisibleRect.maxY < s.documentView!.frame.height - 40, "the note starts out of sight")
    c.openNote(0); wait(0.8)
    guard let f = AppDelegate.field("q0.note", in: h) else { expect(false, "the note box is there"); return }
    let r = f.convert(f.bounds, to: s.documentView)
    expect(s.documentVisibleRect.origin.y > before && s.documentVisibleRect.intersects(r) && s.documentVisibleRect.maxY >= r.maxY - 1, "Add note scrolls to the box")
    w.contentView = nil
}
