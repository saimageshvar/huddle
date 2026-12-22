import SwiftUI

func testCarryOver() {
    turnOn("CarryOver")
    let store = Store()
    let f = labFeatures.first { $0.id == "CarryOver" }!
    let (a, _) = openCall(store)
    a.threads[0] = [ChatMsg(mine: true, text: "Will Redis cost more?"), ChatMsg(mine: false, text: "About 15 dollars a month.\nPICK: Q1 2")]
    a.select(0, 1)
    store.respond(a, a.answerResponse())
    let (b, _) = openCall(store)
    shot("carry", RootView(store: store))
    let t = f.chatContext(b, 1)
    expect(t.contains("About 15 dollars a month.") && t.contains("the user answered In memory"), t)
    expect(!t.contains("PICK:"), "without the hidden line")
    expect(f.chatContext(b, 0).isEmpty, "told once")
    let (c, _) = openCall(store, makeRequest(session: "other"))
    expect(f.chatContext(c, 0).isEmpty, "not for another session")
}
