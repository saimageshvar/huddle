import SwiftUI

func testPlainWords() {
    turnOn("PlainWords")
    let store = Store()
    let (c, hook) = openCall(store)
    let st = c.lab(Plain.self)
    if !live { OneShot.fake = { _ in ["question": "Where should we keep login sessions?", "descriptions": ["All servers share it.", "Gone after a restart.", "Removes it for good."]] } }
    st.toggle(c, 0)
    expect(st.busy.contains(0), "shows it is working")
    wait(60) { st.busy.isEmpty }
    expect(st.error[0] == nil, "no error: \(st.error[0] ?? "")")
    expect(c.shown(0).question != twoQuestions[0].question, "the question is reworded: \(c.shown(0).question)")
    expect(c.shown(0).options[0].label == "Redis (Recommended)", "labels stay")
    shot("plain", RootView(store: store))
    c.select(0, 1)
    st.toggle(c, 0)
    expect(c.shown(0).question == twoQuestions[0].question, "one click brings the original back")
    if !live {
        OneShot.fake = { _ in ["question": "Q", "descriptions": ["only one"]] }
        st.toggle(c, 1)
        wait(2) { st.busy.isEmpty }
        expect(st.error[1] != nil && !st.on.contains(1), "a rewrite that does not line up is refused")
    }
    store.respond(c, c.answerResponse())
    expect(received(hook)?.answers?[twoQuestions[0].question] == "In memory", "the answer goes back under the original question")
}
