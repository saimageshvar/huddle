import SwiftUI

func testCouncil() {
    turnOn("Council")
    let store = Store()
    let (c, _) = openCall(store)
    let st = c.lab(CouncilVotes.self)
    if !live {
        OneShot.fake = { p in
            p.contains("You assume every option") ? ["picks": [1], "reason": "Memory loses every session on a restart.", "worry": "If one server is all there will ever be."]
                : p.contains("You own this codebase") ? ["picks": [2], "reason": "It needs no new service.", "worry": ""] : ["picks": [1, 9], "reason": "People stay signed in.", "worry": ""]
        }
    }
    let button = CouncilButton(call: c, st: st, peek: c.peek, i: 0)
    button.press()
    expect(c.peek.side[0] == "Council", "the peek opens at once")
    expect(st.busy(0), "voting")
    wait(110) { !st.busy(0) }
    if live { print("  LIVE", st.summary(c, 0), c.lab(CouncilVotes.self).takeForChat(c, 0)); expect(st.votes[0]?.count == 3, "all three voted"); return }
    expect(st.votes[0]?.count == 3, "three votes")
    expect(st.votes[0]?[2]?.picks == [0], "a vote for an option that does not exist is dropped")
    expect(st.summary(c, 0) == "2 of 3 pick 1", st.summary(c, 0))
    expect(st.takeForChat(c, 0).contains("Skeptic: option 1"), "the assistant hears the vote")
    expect(st.takeForChat(c, 0).isEmpty, "once")
    shot("council", RootView(store: store))
    checkPeek(c, "Council", button.press)
    var asks = 0
    OneShot.fake = { _ in asks += 1; return nil }
    st.ask(c, 0)
    wait(5) { !st.busy(0) }
    expect(asks == 3 && st.failed[0] == 3 && st.summary(c, 0).isEmpty, "Vote again asks all three, and all can fail")
    c.openPeek(0, "Council"); shot("council-failed", RootView(store: store))
}
