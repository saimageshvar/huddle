import SwiftUI

/// The chat at its narrowest with long text: everything fits, and everything the user can do is still there.
func testChatLook() {
    OneShot.fake = { _ in nil }
    for f in labFeatures { Labs.shared.set(f, true) }
    for l in Lab.allCases { Labs.shared.set(l, true) }
    let lay = LayoutState.shared
    defer { lay.zoomed = false; Labs.shared.allOff(); NSApp.appearance = NSAppearance(named: .aqua) }
    let store = Store(), c = busyCall(store)

    let word = String(repeating: "session_store_survives_deploys_", count: 4)
    var asked = ChatMsg(mine: true, text: "Where is it kept? \(word)")
    asked.pasted = [PastedText(text: String(repeating: "\(word)\n", count: 30))]
    let rich = ChatMsg(mine: false, text: """
    ## Where sessions live
    See [the design notes](https://example.com/\(word)) and `\(word)`.

    - In memory today
      - lost on every restart
    1. Then Redis

    > \(word)

    ```
    let store = SessionStore(\(word))
    ```

    | Option | What it costs | What could break | Easy to undo |
    |---|---|---|---|
    | 1. Redis | A service to run and watch | The job queue slows down | Yes, flip a flag |
    | 3. Cookies | Nothing | Signing out early | No |
    """)
    var failed = ChatMsg(mine: false, text: "Could not start the assistant. Is the claude command installed? \(word)")
    failed.failed = true
    var writing = ChatMsg(mine: false, text: "Yes. Keep new sessions in memory and", live: true)
    writing.steps = (1...7).map { ChatStep(id: "\($0)", label: "Reading \(word)", done: $0 < 7) }
    let thinking = ChatMsg(mine: false, text: "", live: true)

    c.threads[0].insert(contentsOf: [asked, rich, failed], at: 0)
    let long = "Wrote “\(word)” as Something else on Q1"
    _ = c.perform("set_note", ["q": 1, "text": word, "mode": "replace"])
    _ = c.perform("set_other", ["q": 2, "text": word])
    for kind in ["send_answers", "dismiss"] { _ = c.perform("propose", ["kind": kind]) }
    var undone = ActionNote(summary: long)
    undone.undone = true
    c.insertConfirm(undone)

    let chat = LayoutState.chatMin - 32
    func fits<V: View>(_ name: String, _ width: CGFloat, _ v: V) {
        let got = NSHostingController(rootView: v).sizeThatFits(in: CGSize(width: width, height: 10_000)).width
        expect(got <= width + 1, "\(name) needs \(Int(got)) of \(Int(width))")
    }
    for (n, m) in (c.threads[0] + [writing, thinking]).enumerated() { fits("message \(n + 1)", chat, MsgView(call: c, i: 0, msg: m)) }
    fits("chat header", LayoutState.chatMin, ChatPane(call: c, i: 0).header)
    fits("asks", LayoutState.chatMin, ChatPane(call: c, i: 0).asks)
    fits("open story", LayoutState.chatMin, StoryHeader(call: c, open: true))
    fits("message box", LayoutState.chatMin, ChatPane(call: c, i: 0).composer)
    c.pastes["q0.chat"] = [PastedText(text: String(repeating: "\(word)\n", count: 12))]
    c.q[0].input = word
    fits("message box with long text", LayoutState.chatMin, ChatPane(call: c, i: 0).composer)
    c.pastes["q0.chat"] = nil
    c.q[0].input = "/"
    fits("slash menu", chat, SlashPalette(call: c, i: 0))
    let menu = NSHostingController(rootView: SlashPalette(call: c, i: 0)).sizeThatFits(in: CGSize(width: 1000, height: 200))
    expect(menu.width <= 360 && menu.height <= 201, "the menu is at most 360 wide and scrolls when short: \(menu)")
    c.q[0].input = ""
    fits("model list", LayoutState.chatMin + 20, ModelPicker(call: c).panel)

    // What can be done, read off the screen the way VoiceOver reads it.
    let calm = Store(), d = designCall(calm)
    func reachable(_ call: CallModel, zoomed: Bool = false) -> [String] {
        lay.zoomed = zoomed
        return spoken(ChatPane(call: call, i: 0, zoomed: zoomed), CGSize(width: zoomed ? 800 : LayoutState.chatMin, height: 2400))
    }
    func has(_ all: [String], _ names: [String], _ when: String) {
        for n in names { expect(all.contains { $0.hasPrefix(n) }, "\(when): \(n) is there") }
    }
    let usual = reachable(d)
    has(usual, ["Compare", "Zoom the chat", "Story so far", "Add to note", "Verify", "Copy", "Ask the advisor", "What would you pick?",
                "Pick 1 and add a note about memory", "Compare the costs", "Model and effort", "Send (Enter)", "Assistant's confidence: low"], "a finished reply")
    has(reachable(d, zoomed: true), ["Exit zoom"], "bigger chat")
    d.threads[0].append(writing)
    let busy = reachable(d)
    has(busy, ["2 earlier steps", "Working…", "Stop"], "a reply being worked on")
    expect(!busy.contains("What would you pick?"), "the links above the box hide while the assistant is busy")
    d.threads[0].removeLast()

    d.lastChatQ = 0
    var turn = ChatMsg(mine: false, text: "Done.", live: true)
    turn.req = 1
    d.threads[0].append(turn)
    _ = d.perform("set_note", ["q": 1, "text": "One", "mode": "replace"])
    _ = d.perform("set_note", ["q": 2, "text": "Two", "mode": "replace"])
    d.threads[0][d.threads[0].count - 1].live = false
    has(reachable(d), ["Undo", "Undo all 2"], "changes the assistant made")
    _ = d.perform("propose", ["kind": "send_answers"])
    has(reachable(d), ["Cancel", "Send"], "a change that needs a yes")

    d.threads[0] = [ChatMsg(mine: false, text: "Take cookies.\nPICK: Q1 3")]
    has(reachable(d), ["Select Signed cookies"], "a suggested pick")
    d.select(0, 2)
    has(reachable(d), ["Selected: Signed cookies"], "a pick already made")

    Labs.shared.set(Lab.compare, false); Labs.shared.set(Lab.checkClaim, false); Labs.shared.set(Lab.storySoFar, false)
    d.threads[0] = [ChatMsg(mine: false, text: "Take cookies.")]
    let off = reachable(d)
    for n in ["Compare", "Verify", "Story so far"] { expect(!off.contains(n), "\(n) is gone with its lab off") }
    for f in labFeatures { Labs.shared.set(f, true) }
    for l in Lab.allCases { Labs.shared.set(l, true) }

    lay.zoomed = false
    c.threads[0].append(writing)
    for (name, look) in [("chat-hard", NSAppearance.Name.aqua), ("chat-hard-dark", .darkAqua)] {
        NSApp.appearance = NSAppearance(named: look)
        shot(name, ChatPane(call: c, i: 0), CGSize(width: LayoutState.chatMin, height: 2100))
        shot(name + "-story", VStack { StoryHeader(call: c, open: true); Spacer(); ChatPane(call: c, i: 0).composer }.background(T.side), CGSize(width: LayoutState.chatMin, height: 300))
        shot(name + "-models", ModelPicker(call: c).panel, CGSize(width: 320, height: 210))
        c.pastes["q0.chat"] = [PastedText(text: String(repeating: "\(word)\n", count: 12))]
        c.q[0].input = "Would a mix of both work, and what happens to \(word) on the next deploy?"
        shot(name + "-box", ChatPane(call: c, i: 0).composer.background(T.side), CGSize(width: LayoutState.chatMin, height: 300))
        c.pastes["q0.chat"] = nil
        c.q[0].input = "/"
        shot(name + "-menu", ChatPane(call: c, i: 0), CGSize(width: LayoutState.chatMin, height: 512))
        c.q[0].input = ""
    }
}

/// Every label, title and value in a view's accessibility tree.
private func spoken<V: View>(_ v: V, _ size: CGSize) -> [String] {
    // SwiftUI builds the tree only once something asks for the enhanced interface.
    (NSApp as AnyObject).accessibilitySetValue?(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let h = NSHostingView(rootView: v.frame(width: size.width, height: size.height))
    w.contentView = h
    wait(0.3)
    var out: [String] = []
    func read(_ o: NSObject, _ key: String) -> Any? {
        o.responds(to: NSSelectorFromString(key)) ? o.perform(NSSelectorFromString(key))?.takeUnretainedValue() : nil
    }
    func walk(_ node: Any) {
        guard let o = node as? NSObject else { return }
        out += ["accessibilityLabel", "accessibilityTitle", "accessibilityValue"].compactMap { read(o, $0) as? String }.filter { !$0.isEmpty }
        (read(o, "accessibilityChildren") as? [Any] ?? []).forEach(walk)
    }
    walk(h)
    w.contentView = nil
    return out
}
