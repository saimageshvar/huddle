import SwiftUI

func testIfThen() {
    turnOn("IfThen")
    let store = Store()
    let (c, _) = openCall(store)
    let st = c.lab(Branches.self)
    c.select(0, 1)
    st.begin(c, 0)
    expect(st.fallback[0] == 1, "starts from your pick")
    expect(st.text(twoQuestions[0], 0) == nil, "not usable without a condition")
    st.rows[0]![0].condition = "we run more than one server"
    st.rows[0]!.append(Branch(condition: "nobody knows", option: -1))
    let t = st.text(twoQuestions[0], 0) ?? ""
    expect(t.contains("- If we run more than one server: option 1, Redis.\n- Else if nobody knows: stop and ask me.\n- Otherwise: option 2, In memory."), t)
    shot("ifthen", IfThenPanel(q: twoQuestions[0], st: st, i: 0) { _ in }, CGSize(width: 600, height: 190))
}
