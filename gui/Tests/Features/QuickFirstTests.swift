import SwiftUI

func testQuickFirst() {
    turnOn("QuickFirst")
    let store = Store()
    let easy = [Question(question: "Tabs or spaces?", header: "Style", multiSelect: false, options: [option("Tabs"), option("Spaces")])]
    let (big, _) = openCall(store)
    let (quick, _) = openCall(store, makeRequest(easy, session: "b", title: "Formatter"))
    let (quick2, _) = openCall(store, makeRequest(easy, session: "c", title: "Linter"))
    expect(store.ordered.map(\.id) == [quick.id, quick2.id, big.id], "quick ones first, oldest first in each group")
    shot("quickfirst", RootView(store: store))
    store.selected = quick.id
    store.respond(quick, quick.answerResponse())
    expect(store.selected == quick2.id, "the next one in the list opens")
    expect(QuickFirst.wait(125) == "2 min" && QuickFirst.wait(3720) == "1 h 2 min", "waits read well")
}
