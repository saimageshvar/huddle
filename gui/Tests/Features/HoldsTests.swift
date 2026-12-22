import SwiftUI

/// The labs that hold a response, together.
func testHolds() {
    for f in labFeatures { Labs.shared.set(f, ["OneWayDoor", "SecretGuard", "UndoSend", "HowSure"].contains(f.id)) }
    let store = Store()
    let (c, hook) = openCall(store)
    guard let door = Labs.shared.active.first(where: { $0.id == "OneWayDoor" }) else { return }
    c.select(0, 2)
    let old = c.answerResponse()
    store.respond(c, old)
    c.select(0, 1)
    store.release(door, c, old)
    wait(0.1)
    expect(received(hook) == nil, "an answer changed under the sheet does not send the old one")
    wait(7) { store.calls.isEmpty }
    expect(received(hook)?.answers?[twoQuestions[0].question] == "In memory", "the new one goes out")
}
