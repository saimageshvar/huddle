import SwiftUI

func testBlindPick() {
    turnOn("BlindPick")
    let store = Store()
    let (c, hook) = openCall(store)
    expect(!c.shownLabel(0, "Redis (Recommended)").1, "the tag is hidden before a pick")
    expect(c.shownLabel(0, "Redis (Recommended)").0 == "Redis", "and not left in the label")
    shot("blind-before", RootView(store: store))
    c.select(0, 1)
    expect(c.shownLabel(0, "Redis (Recommended)").1, "the tag shows after a pick")
    shot("blind-after", RootView(store: store))
    c.clear(0); c.select(0, 0)
    store.respond(c, c.answerResponse())
    expect(received(hook)?.answers?[twoQuestions[0].question] == "Redis (Recommended)", "the agent still gets its own label")
}
