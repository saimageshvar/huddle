import SwiftUI

func testYouDecide() {
    turnOn("YouDecide")
    let store = Store()
    let (c, hook) = openCall(store)
    let l = DecideLimits()
    l.on = [0, 1]; l.extra = " Finish today. "
    expect(l.text == "You decide. Limits:\n- Keep it easy to undo.\n- Add no new dependencies or services.\n- Finish today.\nTell me in one line what you picked and why, then go on.", l.text)
    l.on = []; l.extra = ""
    expect(l.text == "You decide. Tell me in one line what you picked and why, then go on.", l.text)
    l.on = [0, 3]
    shot("youdecide", DecidePanel(limits: l) {}, CGSize(width: 420, height: 290))
    _ = c.perform("set_other", ["q": 1, "text": l.text])
    store.respond(c, c.answerResponse())
    expect(received(hook)?.answers?[twoQuestions[0].question] == l.text, "sent as the answer")
}
