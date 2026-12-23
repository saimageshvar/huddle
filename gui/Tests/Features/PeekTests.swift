import SwiftUI

/// With a result there: Esc closes the peek, a second press shows it again and pays for nothing, and turning the lab off closes it.
func checkPeek(_ c: CallModel, _ id: String, _ press: () -> Void) {
    func open(_ i: Int) -> Bool { c.peek.side[i] == id || c.peek.centre[i] == id }
    let old = OneShot.fake
    defer { OneShot.fake = old }
    var asked = 0
    OneShot.fake = { _ in asked += 1; return nil }
    if !open(0) { press() }
    c.tab = 1
    expect(!open(1) && !c.escapePeek() && open(0), "\(id): each question has its own peek")
    c.tab = 0
    expect(c.escapePeek() && !open(0), "\(id): Esc closes it")
    expect(!c.escapePeek(), "\(id): the next Esc is free for something else")
    press()
    expect(open(0) && asked == 0, "\(id): a second press shows the same result")
    let f = labFeatures.first { $0.id == id }!
    Labs.shared.set(f, false)
    expect(!open(0), "\(id): turning the lab off closes it")
    Labs.shared.set(f, true)
    press()
    expect(open(0) && asked == 0, "\(id): the result is still there after turning it back on")
}

func testPeek() {
    turnOn("Council", "DecisionMatrix")
    OneShot.fake = { _ in nil }
    let store = Store()
    let (c, _) = openCall(store)
    c.threads[0] = [ChatMsg(mine: true, text: "Why?")]
    c.q[0].input = "half a mess"
    LayoutState.shared.chatCollapsed = true
    c.openPeek(0, "Council")
    expect(!LayoutState.shared.chatCollapsed, "a folded chat opens for the peek")
    c.openPeek(0, "DecisionMatrix")
    expect(c.escapePeek() && c.peek.side[0] == nil, "one result replaces the other")
    expect(c.threads[0].count == 1 && c.q[0].input == "half a mess", "the chat comes back as it was")
}
