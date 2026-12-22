import Foundation

func testCore() {
    let store = Store()
    let (c, hook) = openCall(store)
    c.select(0, 1)
    c.q[1].note = "keep it short"
    store.respond(c, c.answerResponse())
    let r = received(hook)
    expect(r?.kind == "answer", "the answer reaches the hook")
    expect(r?.answers?["Which cache should the session store use?"] == "In memory", "the picked label is sent")
    expect(r?.annotations?["Which checks run before merge?"]?["notes"] == "keep it short", "the note is sent")
    expect(store.calls.isEmpty, "an answered call leaves the inbox")
    let (c2, _) = openCall(store)
    shot("core", RootView(store: store))
    expect(c2.shownLabel(0, "Redis (Recommended)").1, "the tag shows with no labs on")
}
