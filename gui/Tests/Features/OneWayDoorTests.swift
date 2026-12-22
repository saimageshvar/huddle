import SwiftUI

func testOneWayDoor() {
    turnOn("OneWayDoor")
    for t in ["Delete the cache", "Force-push the branch", "Drops the cache table for good.", "Deploy to production now", "This cannot be undone", "Email all customers"] {
        expect(OneWay.match(option(t)) != nil, "risky: \(t)")
    }
    for t in ["Works without deleting anything", "Never force push", "Add a drop shadow", "Keep it local", "Does not touch or delete rows", "Drop the subject line", "Rotate the image"] {
        expect(OneWay.match(option(t)) == nil, "fine: \(t) (\(OneWay.match(option(t)) ?? ""))")
    }
    let store = Store()
    let (c, hook) = openCall(store)
    c.select(0, 2)
    store.respond(c, c.answerResponse())
    expect(received(hook) == nil && c.lab(OneWay.self).ask != nil, "a risky pick is held")
    shot("oneway", RootView(store: store))
    let app = AppDelegate()
    app.window = NSWindow(); app.store.calls = [c]; app.store.selected = c.id
    let f = labFeatures.first { $0.id == "OneWayDoor" }!
    expect(f.key(app, keyPress(app.window, 18, "1")) && c.lab(OneWay.self).ask != nil, "number keys do nothing under the sheet")
    expect(f.key(app, keyPress(app.window, 53, "\u{1b}")) && c.lab(OneWay.self).ask == nil, "Esc closes the sheet and nothing else")
    store.release(labFeatures.first { $0.id == "OneWayDoor" }!, c, c.answerResponse())
    expect(received(hook) != nil, "holding the button sends it")
    let (d, hook2) = openCall(store)
    d.select(0, 1)
    store.respond(d, d.answerResponse())
    expect(received(hook2) != nil, "a safe pick is not held")
}
