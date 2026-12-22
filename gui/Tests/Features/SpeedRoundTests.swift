import SwiftUI

func testSpeedRound() {
    turnOn("SpeedRound")
    let app = AppDelegate(); app.window = NSWindow()
    let store = app.store, d = Deck.shared, f = labFeatures.first { $0.id == "SpeedRound" }!
    let easy = [Question(question: "Tabs or spaces?", header: "Style", multiSelect: false, options: [option("Tabs"), option("Spaces")])]
    let (a, hookA) = openCall(store)
    let (b, hookB) = openCall(store, makeRequest(easy, session: "b", title: "Formatter"))
    func press(_ s: String, _ code: UInt16 = 0) { expect(f.key(app, keyPress(app.window, code, s)), "takes \(s)"); wait(0.3) }
    d.start(store)
    expect(d.cards.count == 3, "every unanswered question")
    shot("speed", RootView(store: store))
    press("2"); expect(d.at == 1 && a.answerText(0) == "In memory", "a number answers and moves on")
    press("1"); press("2"); expect(d.at == 1 && a.q[1].picked == [0, 1], "choose-any stays put")
    press("\r", 36); press("s")
    expect(d.at == 3 && d.ready.map(\.id) == [a.id], "only a complete session is ready")
    shot("speed-end", RootView(store: store))
    expect(received(hookA) == nil && received(hookB) == nil, "nothing is sent on the way")
    press("", 123); press("9"); expect(!b.answered(0), "a number with no option does nothing")
    press("1"); expect(d.ready.count == 2, "now both")
    press("\u{1b}", 53); expect(!d.open, "Esc leaves")
    expect(!f.key(app, keyPress(app.window, 0, "1")), "and gives the keys back")
}
