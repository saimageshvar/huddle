import SwiftUI

func testDraftRecovery() {
    turnOn("DraftRecovery")
    let f = labFeatures.first { $0.id == "DraftRecovery" } as! DraftRecovery
    let store = Store()
    let (c, _) = openCall(store)
    f.tick(store)
    expect(!FileManager.default.fileExists(atPath: DraftRecovery.path(c.request)), "nothing is written for an untouched question")
    c.select(0, 1); c.q[0].note = "half a thou"
    c.threads[0] = [ChatMsg(mine: true, text: "Is memory enough?"), ChatMsg(mine: false, text: "For one server, yes.")]
    f.tick(store)
    store.cancel(fd: c.fd)

    let after = Store()
    let (d, hook) = openCall(after)
    expect(d.answerText(0) == "In memory" && d.q[0].note == "half a thou", "picks and note come back")
    expect(d.threads[0].count == 2, "so does the chat")
    shot("recovered", RootView(store: after))
    d.threads[0] += [ChatMsg(mine: true, text: "And two?"), ChatMsg(mine: false, text: "", live: true)]
    let ctx = f.chatContext(d, 0)
    expect(ctx.contains("For one server, yes.") && !ctx.contains("And two?"), "the new assistant is told what was said")
    expect(f.chatContext(d, 0).isEmpty, "once")
    let (other, _) = openCall(after, makeRequest(session: "bbbb2222"))
    expect(!other.answered(0), "another session does not get it")
    after.respond(d, d.answerResponse())
    expect(received(hook) != nil && !FileManager.default.fileExists(atPath: DraftRecovery.path(d.request)), "sending clears the draft")
}
