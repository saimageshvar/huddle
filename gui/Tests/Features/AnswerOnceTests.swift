import SwiftUI

func testAnswerOnce() {
    turnOn("AnswerOnce")
    let store = Store()
    var other = twoQuestions
    other[0].question = "Which cache should the session store use now?"
    other[0].options = [option("In memory (Recommended)"), option("Redis"), option("Delete the cache")]
    other[1].options.removeLast()
    let (a, _) = openCall(store)
    let (b, hook) = openCall(store, makeRequest(other, session: "bbbb2222", title: "Checkout page"))
    expect(AnswerOnce.twins(store, a, 0).count == 1, "same options, nearly the same words")
    expect(AnswerOnce.twins(store, a, 1).isEmpty, "different options are a different question")
    a.select(0, 1); a.q[0].note = "One server only."
    a.select(1, 0)
    store.respond(a, a.answerResponse())
    expect(b.q[0].picked == [0], "matched by name, not by number: \(b.q[0].picked)")
    expect(b.q[0].note == "One server only." && !b.answered(1), "note too; the other question is left alone")
    expect(received(hook) == nil && b.live, "nothing is sent for you")
    shot("answeronce", RootView(store: store))
    let (c, _) = openCall(store, makeRequest(session: "cccc", title: "Third"))
    c.select(0, 0)
    store.respond(b, b.answerResponse())
    expect(c.q[0].picked == [0], "an answer you already gave is not replaced")
}
