import SwiftUI

/// The labs that came before App/Features.
func testSideLabs() {
    turnOn()
    for l in Lab.allCases where l != .followThrough { Labs.shared.set(l, true) }
    OneShot.fake = { _ in nil }
    let store = Store()
    let (c, _) = openCall(store)
    c.optionBut(0, 0)
    expect(c.q[0].other == "Redis, but ", "This, but… starts from the option")
    c.optionBut(0, 1)
    expect(c.q[0].other == "In memory, but ", "another option replaces an untouched start")
    c.q[0].other += "with a cap"; c.optionBut(0, 0)
    expect(c.q[0].other == "In memory, but with a cap", "and never what you typed")

    c.threads[0] = [ChatMsg(mine: false, text: "Fine.\nNote: Keep the API.")]
    c.acceptGhost(0, c.ghostNote(0)!)
    c.q[0].note = "Keep the public API."
    expect(c.ghostNote(0) == nil, "a suggested note you took and edited does not come back")

    c.q[0].input = "/pick in memory"
    expect(c.runSlash(0, "/pick in memory") && c.answerText(0) == "In memory", "/pick takes a name with a space")
    expect(c.runSlash(0, "/pick 1") && c.answerText(0) == "Redis (Recommended)", "and a number")
    expect(c.runSlash(0, "/pi") && c.q[0].input == "/pick ", "Enter completes a half-typed command")
    expect(c.runSlash(0, "/verify 9") && c.flash?.contains("1 to 3") == true && c.threads[0].last?.mine != true, "/verify with a wrong number says so")
    expect(c.runSlash(0, "/explain") && c.threads[0].last?.mine != true, "/explain needs a word")
    expect(!c.runSlash(0, "/etc/hosts looks odd"), "a path is a normal message")

    var qs = twoQuestions
    qs[1].options[0].label = "Lint (Recommended)"; qs[1].options[1].label = "Unit tests (Recommended)"
    let (d, _) = openCall(store, makeRequest(qs, session: "d"))
    d.fillRecommended()
    expect(d.q[0].picked == [0] && d.q[1].picked == [0, 1], "every recommended choice on a choose-any question")
    expect(d.threads[1].contains { $0.action != nil }, "with the Undo in that question's chat")
    store.respond(d, d.answerResponse())
    let p = Precedents.matches(qs[0])
    expect(p.first?.answer == "Redis", "the same question asked again shows last time's answer: \(p.map(\.answer))")

    expect(Terms.find(Question(question: "Fix AP-123 with UTF-8 or SHA-256?", header: nil, multiSelect: nil, options: [])) == ["AP-123"], "UTF-8 is not a ticket")
    c.explain("Redis"); wait(0.2)
    expect(c.termFailed.contains("Redis"), "a failed lookup can be tried again")
    let chips = ["chips": [["label": "Go on", "say": "go"], ["label": "Pick", "tool": "select_options"]]]
    expect(replyChips(chips).map(\.id) == replyChips(chips).map(\.id), "chips keep their identity between redraws")
    expect(EvidenceLinks.url("gui/App/Labs.swift", "3", root: FileManager.default.currentDirectoryPath) != nil, "a path from the repository's top links too")

    c.startBrief(); wait(0.3)
    expect(c.brief?.error != nil, "a failed read says so")
    OneShot.fake = { _ in ["points": [["q": 0, "text": "Redis is already running."]], "story": "Line"] }
    c.startBrief(force: true); wait(0.4)
    expect(c.brief?.points.count == 1 && c.brief?.error == nil, "and can be tried again")

    Labs.shared.set(.followThrough, true)
    let t = huddleHome + "/t.jsonl"
    try? "x".write(toFile: t, atomically: true, encoding: .utf8)
    for _ in 0..<2 { let (e, _) = openCall(store, makeRequest(session: "w", transcript: t)); e.select(0, 0); store.respond(e, e.answerResponse()) }
    expect(store.watches.count == 1, "a newer answer in the same session replaces the old watch")
    store.watches[0].stop()
    expect(store.watches.isEmpty, "a finished watch leaves the sidebar")
    Labs.shared.allOff()
}
