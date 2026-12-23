import SwiftUI

func testDecisionMap() {
    turnOn("DecisionMap")
    let store = Store()
    let (c, _) = openCall(store)
    let st = c.lab(Maps.self)
    if !live {
        OneShot.fake = { _ in ["options": [
            ["option": 2, "effects": [["text": "Nothing new to run", "tone": "good", "then": [["text": "Works on day one", "tone": "good"]]], ["text": "Restart signs everyone out", "tone": "bad", "then": [["text": "Support tickets after each deploy", "tone": "bad"], ["text": "Pressure to deploy less", "tone": "bad"]]]]],
            ["option": 1, "effects": [["text": "Sessions survive restarts", "tone": "good", "then": []], ["text": "One more service to watch", "tone": "bad", "then": [["text": "Needs an alert and an upgrade plan", "tone": "neutral"]]]]],
            ["option": 8, "effects": [["text": "x", "tone": "good", "then": []]]]]] }
    }
    let button = MapButton(call: c, st: st, peek: c.peek, i: 0)
    button.press()
    expect(c.peek.centre[0] == "DecisionMap", "the peek opens at once")
    wait(110) { st.busy.isEmpty }
    expect(st.error[0] == nil, "no error: \(st.error[0] ?? "")")
    let n = st.lanes[0] ?? []
    if live { for l in n { print("  LIVE", l.name); for e in l.effects { print("   ", e.tone, e.text); e.then.forEach { print("       ", $0.tone, $0.text) } } } }
    else {
        expect(n.map(\.name) == ["Redis", "In memory"], "options in order; an unknown one is dropped")
        expect(n[1].effects.reduce(0) { $0 + $1.count(.bad) } == 3, "later effects count too")
        c.select(0, 1)
    }
    shot("map", RootView(store: store))
    if !live { checkPeek(c, "DecisionMap", button.press) }
}
