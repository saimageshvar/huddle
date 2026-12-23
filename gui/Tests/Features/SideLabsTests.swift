import SwiftUI

/// The labs that came before App/Features.
func testSideLabs() {
    turnOn()
    for l in Lab.allCases { Labs.shared.set(l, true) }
    OneShot.fake = { _ in nil }
    let store = Store()
    let (c, _) = openCall(store)
    c.threads[0] = [ChatMsg(mine: false, text: "Fine.\nNote: Keep the API.")]
    c.acceptGhost(0, c.ghostNote(0)!)
    c.q[0].note = "Keep the public API."
    expect(c.ghostNote(0) == nil, "a suggested note you took and edited does not come back")

    c.q[0].input = "/pick in memory"
    expect(c.runSlash(0, "/pick in memory") && c.answerText(0) == "In memory", "/pick takes a name with a space")
    expect(c.runSlash(0, "/pick 1") && c.answerText(0) == "Redis (Recommended)", "and a number")
    expect(c.runSlash(0, "/pi") && c.q[0].input == "/pick ", "Enter completes a half-typed command")
    expect(c.runSlash(0, "/verify 9") && c.flash?.contains("1 to 3") == true && c.threads[0].last?.mine != true, "/verify with a wrong number says so")
    expect(!c.runSlash(0, "/etc/hosts looks odd"), "a path is a normal message")


    let chips = ["chips": [["label": "Go on", "say": "go"], ["label": "Pick", "tool": "select_options"]]]
    expect(replyChips(chips).map(\.id) == replyChips(chips).map(\.id), "chips keep their identity between redraws")

    func chip(_ x: [String: Any]) -> ReplyChip { replyChips(["chips": [x]])[0] }
    let (e, _) = openCall(store, makeRequest(session: "e"))
    e.q[0].note = "Mine."
    let both = chip(["label": "Select 1 + add note", "actions": [["tool": "select_options", "args": ["q": 1, "options": ["1"]]], ["tool": "mcp__huddle__set_note", "args": ["q": 1, "text": "Keep the API."]]]])
    e.runChip(0, both)
    expect(e.q[0].picked == [0] && e.q[0].note == "Mine.\nKeep the API.", "one button picks and adds the note, keeping what was typed")
    e.runChip(0, both)
    expect(e.q[0].note == "Mine.\nKeep the API.", "a second press does not repeat the note")
    let (g, _) = openCall(store, makeRequest(session: "g"))
    g.runChip(0, both)
    let last = g.threads[0].last!.id
    expect(g.turnUndoCount(0, last) == 2, "its changes share one Undo")
    g.undoTurn(0, last)
    expect(g.q[0].picked.isEmpty && g.q[0].note.isEmpty, "which takes both back")
    expect(chip(["label": "Pick 2 with a note", "tool": "select_options", "args": ["options": ["2"], "note": "Cap it."]]).steps.map(\.tool) == ["select_options", "set_note"], "a note inside a pick is not lost")
    expect(chip(["label": "Select 1 + add note", "tool": "select_options", "args": ["options": ["1"]]]).say != nil, "a button that lacks half of its label asks the assistant to do both")
    expect(chip(["label": "Add a note", "tool": "set_note", "args": ["text": "x"]]).say == nil, "a plain note stays a direct button")

    c.startBrief(); wait(0.3)
    expect(c.brief?.error != nil, "a failed read says so")
    OneShot.fake = { _ in ["points": [["q": 0, "text": "Redis is already running."]], "story": "Line"] }
    c.startBrief(force: true); wait(0.4)
    expect(c.brief?.points.count == 1 && c.brief?.error == nil, "and can be tried again")
    Labs.shared.allOff()
}
