import SwiftUI

func testAgentView() {
    turnOn("AgentView")
    let store = Store()
    let (c, hook) = openCall(store)
    c.select(0, 1)
    c.q[0].note = "Keep the API."
    let t = AgentView.text(c)
    expect(t.contains("→ In memory\nnotes: Keep the API."), t)
    expect(t.contains(skippedAnswer), "a skipped question shows as skipped")
    shot("agentview", AgentViewPanel(call: c), CGSize(width: 560, height: 300))
    store.respond(c, c.answerResponse())
    let r = received(hook)
    expect(t.contains(r?.annotations?[twoQuestions[0].question]?["notes"] ?? "missing"), "the same text is what goes out")
}
