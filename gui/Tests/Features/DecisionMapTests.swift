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
    st.draw(c, 0)
    wait(110) { st.busy.isEmpty }
    expect(st.error[0] == nil, "no error: \(st.error[0] ?? "")")
    let n = st.nodes[0] ?? []
    if live { for x in n { print("  LIVE", String(repeating: "  ", count: x.column), x.tone, x.text) } }
    else {
        expect(n.filter { $0.column == 0 }.map(\.text) == ["1. Redis", "2. In memory"], "options in order; an unknown one is dropped")
        for col in 0..<3 {
            let ys = n.filter { $0.column == col }.map(\.y).sorted()
            expect(zip(ys, ys.dropFirst()).allSatisfy { $1 - $0 >= MapPanel.box.height }, "no boxes overlap in column \(col)")
        }
    }
    shot("map", MapPanel(st: st, i: 0), CGSize(width: 900, height: 420))
}
