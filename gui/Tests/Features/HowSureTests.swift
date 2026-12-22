import SwiftUI

func testHowSure() {
    turnOn("HowSure")
    let store = Store()
    let (c, hook) = openCall(store)
    c.select(0, 1)
    c.q[0].note = "Keep the API."
    c.lab(Sureness.self).levels = [0: .guess, 1: .firm]
    shot("howsure", RootView(store: store))
    store.respond(c, c.answerResponse())
    let r = received(hook)
    let n = r?.annotations?[twoQuestions[0].question]?["notes"] ?? ""
    expect(n.hasPrefix("Keep the API.\nHow sure I am: this is a guess."), "added after the note: \(n)")
    expect(r?.annotations?[twoQuestions[1].question] == nil, "nothing on a skipped question")
}
