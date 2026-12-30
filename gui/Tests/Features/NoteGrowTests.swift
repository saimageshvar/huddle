import SwiftUI

/// A note shows all its lines however it was written, up to a share of the pane, and opens further on request.
func testNoteGrow() {
    let four = "I want to roll out the new SPA to selected orgs. Once enabled, they see all SPA nav entries except the ones marked as rejected. Reject the entries that were left hidden. The flag needs a new name too.\nAsk me before you pick one."
    let long = Array(repeating: four, count: 5).joined(separator: "\n")
    turnOn("Council", "HowSure", "DecisionMap", "DecisionMatrix", "MissingOption")
    func open(_ size: CGSize, _ body: (CallModel, NSView, NSWindow, () -> (seen: CGFloat, all: CGFloat)) -> Void) {
        let store = Store(), (c, _) = openCall(store)
        c.select(0, 0)
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        let h = NSHostingView(rootView: QuestionColumn(store: store, call: c, i: 0, width: size.width).frame(width: size.width, height: size.height))
        w.contentView = h
        wait(0.3)
        body(c, h, w) {
            guard let f = AppDelegate.field("q0.note", in: h), let sv = f.enclosingScrollView else { return (0, 1) }
            return (sv.frame.height, f.frame.height)
        }
        w.contentView = nil
    }
    let usual = CGSize(width: 585, height: 726)
    open(usual) { c, h, w, note in
        expect(note().seen < 40, "an empty note is one line")
        _ = c.perform("set_note", ["q": 1, "text": four, "mode": "replace"])
        wait(1.5)
        expect(note().seen > 60 && note().seen >= note().all - 1, "a note the assistant wrote shows whole: \(note())")
        _ = c.perform("set_note", ["q": 1, "text": "Short.", "mode": "replace"])
        wait(1.5)
        expect(note().seen < 40, "and shrinks again: \(note())")
        c.q[0].note = long
        wait(0.5)
        expect(note().seen > 150 && note().seen < 260 && note().all > note().seen, "a very long one stops and scrolls: \(note())")
        let usualHeight = note().seen
        c.noteBig = [0]
        wait(0.5)
        expect(note().seen > usualHeight + 50, "and opens further on request: \(note())")
    }
    open(usual) { c, h, w, note in
        guard let f = AppDelegate.field("q0.note", in: h) as? NSTextView else { expect(false, "the note is there"); return }
        w.makeFirstResponder(f)
        for word in four.split(separator: " ") { f.insertText(word + " ", replacementRange: f.selectedRange()); wait(0.01) }
        wait(0.3)
        expect(w.firstResponder === f && AppDelegate.field("q0.note", in: h) === f, "typing on to a second line keeps the caret")
        expect(f.string.hasPrefix("I want to roll out the new SPA"), "and every word")
        expect(note().seen >= note().all - 1, "a typed note shows whole: \(note())")
    }
    open(CGSize(width: 320, height: 460)) { c, h, w, note in
        c.q[0].note = long
        wait(0.5)
        guard let sv = AppDelegate.field("q0.note", in: h)?.enclosingScrollView else { expect(false, "the note is there"); return }
        expect(h.bounds.contains(sv.convert(sv.bounds, to: h)), "a long note stays inside the smallest pane")
    }
    for (name, text) in [("none", ""), ("one", "Short."), ("four", four), ("long", long)] {
        let store = Store(), (c, _) = openCall(store)
        c.select(0, 0); c.q[0].note = text
        c.threads[0] = [ChatMsg(mine: false, text: "Take Redis.")]
        shot("note-\(name)", QuestionColumn(store: store, call: c, i: 0, width: 585), usual)
    }
    let store = Store(), (c, _) = openCall(store, makeRequest(session: "wide"))
    c.select(0, 0); c.q[0].note = four; c.threads[0] = [ChatMsg(mine: false, text: "Take Redis.")]
    store.selected = c.id
    LayoutState.shared.zoomed = false
    shot("note-window", RootView(store: store), CGSize(width: 1180, height: 792))
}
