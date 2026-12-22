import SwiftUI

func testUndoSend() {
    turnOn("UndoSend")
    UndoSend.seconds = 5
    let store = Store()
    let (c, hook) = openCall(store)
    c.select(0, 1)
    store.respond(c, c.answerResponse())
    expect(received(hook) == nil && c.live, "nothing leaves at once")
    shot("undosend", RootView(store: store))
    c.lab(Outgoing.self).stop()
    UndoSend.seconds = 0.4
    wait(0.6)
    expect(received(hook) == nil && c.live, "Undo keeps it here")
    store.respond(c, c.answerResponse())
    c.select(0, 0)
    wait(0.6)
    expect(received(hook) == nil && c.live, "an answer changed during the wait is not sent")
    store.respond(c, c.answerResponse())
    wait(1) { store.calls.isEmpty }
    expect(received(hook)?.answers?[twoQuestions[0].question] == "Redis (Recommended)", "it goes after the wait")
    let (d, hook2) = openCall(store)
    d.select(0, 1)
    store.respond(d, d.answerResponse())
    store.respond(d, d.answerResponse())
    expect(received(hook2) != nil && store.calls.isEmpty, "a second press sends now")
    let (e, hook3) = openCall(store)
    store.respond(e, e.answerResponse())
    store.cancel(fd: e.fd)
    wait(0.6)
    expect(received(hook3) == nil, "a question the agent closed is not answered")
    UndoSend.seconds = 5
    let (g, hook4) = openCall(store)
    g.select(0, 1)
    store.respond(g, g.answerResponse())
    store.quitAll()
    expect(received(hook4)?.answers?[twoQuestions[0].question] == "In memory", "quitting sends what was on its way")
}
