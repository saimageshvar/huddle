import SwiftUI

func testMissingOption() {
    turnOn("MissingOption")
    let store = Store()
    let (c, hook) = openCall(store)
    let st = c.lab(Missing.self)
    if !live { OneShot.fake = { _ in ["ideas": [["answer": "Keep sessions in the database we already run.", "why": "The users table already lives in Postgres, so there is no new service.", "cost": "A little slower per request."]]] } }
    st.find(c, 0)
    wait(100) { st.busy.isEmpty }
    expect(st.error[0] == nil, "no error: \(st.error[0] ?? "")")
    if live { for x in st.ideas[0] ?? [] { print("  LIVE \(x.answer) | \(x.why) | \(x.cost)") }; return }
    let idea = st.ideas[0]![0]
    st.use(c, 0, idea)
    expect(c.answerText(0) == idea.answer, "Use this fills Something else")
    expect(c.threads[0].contains { $0.action != nil }, "and can be undone from the chat")
    shot("missing", RootView(store: store))
    store.respond(c, c.answerResponse())
    expect(received(hook)?.answers?[twoQuestions[0].question] == idea.answer, "it is what the agent gets")
}
