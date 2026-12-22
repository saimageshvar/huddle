import SwiftUI

func testSecondSelf() {
    turnOn("SecondSelf")
    let store = Store()
    var calls = 0
    if !live { OneShot.fake = { _ in calls += 1; return ["guesses": [["q": 1, "picks": [2], "why": "You avoid new services."], ["q": 2, "picks": [7], "why": "x"], ["q": 9, "picks": [1], "why": "x"]]] } }
    let (c0, _) = openCall(store)
    c0.lab(Guesses.self).make(c0)
    wait(0.2)
    expect(c0.lab(Guesses.self).picks.isEmpty, "no guess until it has seen enough")
    Decisions.shared.append((0..<6).map { n in Decision(time: 0, session: "s", title: "t", repo: "r", branch: "", cwd: "", header: "h", question: "Add a service or reuse what we have for job \(n)?", options: ["Add a service", "Reuse what we have"], picked: [1], recommended: 0, answer: "Reuse what we have", note: "No new services.", seconds: 5, kind: "answer") })
    let (c, _) = openCall(store, makeRequest(session: "b"))
    let g = c.lab(Guesses.self)
    g.make(c); g.make(c)
    wait(60) { !g.picks.isEmpty }
    if live { print("  LIVE", g.picks); return }
    expect(calls == 1, "asks once")
    expect(g.picks[0]?.picks == [1] && g.picks[1] == nil, "a guess at an option that does not exist is dropped")
    store.selected = c.id
    shot("second-before", RootView(store: store))
    c.select(0, 1)
    shot("second-after", RootView(store: store))
    store.respond(c, c.answerResponse())
    expect(GuessScore.shared.results == [true], "scored on what you sent")
    GuessScore.shared.add(Array(repeating: true, count: 9))
    expect(GuessScore.shared.trusted && GuessScore().results.count == 10, "trusted after ten, kept on disk")
    GuessScore.shared.add([false, false, false])
    expect(!GuessScore.shared.trusted, "and loses that trust")
}
