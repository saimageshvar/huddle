import SwiftUI

/// Everything on at once: nothing is lost, nothing crashes, and both looks draw.
func testAllLabs() {
    OneShot.fake = { _ in nil }
    for f in labFeatures { Labs.shared.set(f, true) }
    for l in Lab.allCases { Labs.shared.set(l, true) }
    expect(Set(labFeatures.map(\.id)).count == labFeatures.count, "ids are unique")
    expect(Set(labFeatures.map(\.title) + Lab.allCases.map(\.title)).count == Labs.shared.total, "titles are unique")
    let store = Store()
    let (c, hook) = openCall(store)
    _ = openCall(store, makeRequest(session: "b", title: "Checkout page"))
    c.select(0, 1); c.select(1, 0)
    c.threads[0] = [ChatMsg(mine: true, text: "Why?"), ChatMsg(mine: false, text: "Because.\nNote: Keep the API.\nPICK: Q1 2")]
    c.q[0].note = "Keep the API."
    let r = RootView(store: store)
    shot("all-light", r)
    NSApp.appearance = NSAppearance(named: .darkAqua)
    shot("all-dark", r)
    c.tab = c.q.count
    shot("all-review", r)
    SettingsState.shared.section = .labs
    shot("settings", SettingsView(), CGSize(width: 900, height: 2600))
    NSApp.appearance = NSAppearance(named: .aqua)
    store.respond(c, c.answerResponse())
    store.respond(c, c.answerResponse())
    expect(received(hook)?.answers?.count == 2, "an answer still gets out")
    Labs.shared.allOff()
    expect(Labs.shared.count == 0, "Turn all off covers the new ones")
}
