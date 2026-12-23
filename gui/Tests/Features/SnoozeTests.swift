import SwiftUI

func testSnooze() {
    turnOn("Snooze")
    let f = labFeatures.first { $0.id == "Snooze" } as! Snooze
    let store = Store()
    let (a, hook) = openCall(store)
    let (b, _) = openCall(store, makeRequest(session: "bbbb2222", title: "Checkout page"))
    var rang = 0
    store.onArrival = { rang += 1 }
    f.put(store, a, until: Date().addingTimeInterval(3600))
    expect(store.waiting == 1, "a snoozed question is not counted")
    expect(store.selected == b.id, "the next one opens")
    expect(store.ordered.map(\.id) == [b.id, a.id], "it moves to the bottom")
    shot("snooze", RootView(store: store))
    f.tick(store)
    expect(rang == 0, "quiet until its time")
    a.lab(SnoozeState.self).until = Date().addingTimeInterval(-1)
    f.tick(store)
    expect(rang == 1 && store.waiting == 2, "comes back like new")
    expect(store.selected == b.id, "without taking the keys from the question you are on")
    let ten = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 1))!
    expect(Calendar.current.component(.day, from: Snooze.morning(ten)) == 23, "at 1:00, until 9:00 is this morning")
    expect(received(hook) == nil, "the agent hears nothing while it waits")
    expect(Snooze.waited(1200) == nil, "a short snooze is not worth a note")
    a.select(0, 0); a.q[0].note = "Keep the API."
    a.lab(SnoozeState.self).since = Date().addingTimeInterval(-9 * 3600)
    store.respond(a, a.answerResponse())
    let note = received(hook)?.annotations?[twoQuestions[0].question]?["notes"] ?? ""
    expect(note.hasPrefix("Keep the API.\nI put this question off for about 9 hours."), "the answer says how long it waited, under your note: \(note)")
}
