import SwiftUI

func testMissingOption() {
    turnOn("MissingOption")
    let store = Store()
    let (c, hook) = openCall(store)
    let st = c.lab(Missing.self)
    if !live { OneShot.fake = { _ in ["ideas": [["answer": "Keep sessions in the database we already run.", "why": "The users table already lives in Postgres, so there is no new service.", "cost": "A little slower per request."]]] } }
    let button = MissingButton(call: c, st: st, peek: c.peek, i: 0)
    button.press()
    expect(c.peek.side[0] == "MissingOption", "the peek opens at once")
    wait(100) { st.busy.isEmpty }
    expect(st.error[0] == nil, "no error: \(st.error[0] ?? "")")
    if live { for x in st.ideas[0] ?? [] { print("  LIVE \(x.answer) | \(x.why) | \(x.cost)") }; return }
    let idea = st.ideas[0]![0]
    st.use(c, 0, idea)
    expect(c.answerText(0) == idea.answer, "Use this fills Something else")
    expect(c.threads[0].contains { $0.action != nil }, "and can be undone from the chat")
    shot("missing", RootView(store: store))
    checkPeek(c, "MissingOption", button.press)
    store.respond(c, c.answerResponse())
    expect(received(hook)?.answers?[twoQuestions[0].question] == idea.answer, "it is what the agent gets")
    st.ideas[0] = []
    shot("missing-none", MissingPeek(call: c, st: st, i: 0).padding(18), CGSize(width: 300, height: 200))
}
