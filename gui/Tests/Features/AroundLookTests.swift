import SwiftUI

/// The strip, the agent list, the review, sending back and Settings, at their narrowest with long text.
func testAroundLook() {
    OneShot.fake = { _ in nil }
    for f in labFeatures { Labs.shared.set(f, true) }
    for l in Lab.allCases { Labs.shared.set(l, true) }
    let lay = LayoutState.shared
    defer { lay.agentsOpen = false; Labs.shared.allOff(); SettingsState.shared.labQuery = ""; NSApp.appearance = NSAppearance(named: .aqua) }
    func size<V: View>(_ v: V, _ width: CGFloat) -> CGSize { NSHostingController(rootView: v).sizeThatFits(in: CGSize(width: width, height: 10_000)) }
    func fits<V: View>(_ name: String, _ v: V, _ width: CGFloat) {
        let got = size(v, width).width
        expect(got <= width + 0.5, "\(name) needs \(Int(got)) of \(Int(width))")
    }
    let long = "A name that goes on for far too long to fit anywhere at all"

    expect(tileLetters("Stay signed in") == "SS" && tileLetters("login") == "LO" && tileLetters("fix/session-store") == "FS" && tileLetters("…") == "?", "two letters from the title")

    let store = Store()
    var qs = (1...4).map { n in
        Question(question: "How should `SessionStore` keep people signed in across deploys and every restart?\nMore about it.", header: n == 3 ? "Release" : "\(long) \(n)", multiSelect: n == 2, options: [
            option("Move all of the sessions to the shared Redis cluster that the job queue already uses (Recommended)", "Survives restarts."), option("Signed cookies"), option("Neither")])
    }
    let c = openCall(store, makeRequest(qs, title: long, branch: "feature/" + long)).call
    let others = (1..<8).map { openCall(store, makeRequest(session: "s\($0)", title: "Agent \($0)")).call }
    let first = store.calls.map { store.tint($0).bg }
    expect(Set(first).count == 8, "the first eight agents have eight colours")
    let gone = others[2]
    store.dismiss(gone)
    let late = openCall(store, makeRequest(session: "late", title: "Late one")).call
    expect(store.tint(late).bg == first[3], "a new agent takes the free colour")
    expect(store.tint(c).bg == first[0] && store.tint(others[6]).bg == first[7], "and the rest keep theirs")

    let snooze = labFeatures.first { $0.id == "Snooze" } as! Snooze
    snooze.put(store, others[0], until: Date().addingTimeInterval(3600))
    others[1].state = .cancelled
    snooze.put(store, others[3], until: Date().addingTimeInterval(3600)); others[3].state = .cancelled
    expect(AgentGroup.snoozed.calls(store).map(\.id) == [others[0].id], "snoozed holds what is put aside")
    expect(AgentGroup.closed.calls(store).map(\.id) == store.ordered.filter { !$0.live }.map(\.id) && AgentGroup.closed.calls(store).count == 2, "closed holds what the agent gave up on, snoozed or not")
    expect(AgentGroup.waiting.calls(store).map(\.id) == store.ordered.filter { $0.live && !$0.silenced }.map(\.id), "waiting keeps the shared order")
    expect(AgentGroup.allCases.flatMap { $0.calls(store) }.count == store.calls.count, "every agent is in one group")
    let row = Sidebar.width - 12
    for k in store.calls { fits("row of \(k.sessionName)", InboxRow(store: store, call: k), row) }
    let lateCall = openCall(store, Request(sessionId: "x", cwd: "/tmp", transcriptPath: "", title: long, branch: "main", questions: twoQuestions, hookPid: 0, late: true)).call
    expect(size(InboxRow(store: store, call: lateCall), row).height > size(InboxRow(store: store, call: c), row).height + 5, "a row says it is also in Claude Code")
    snooze.put(store, lateCall, until: Date().addingTimeInterval(3600))
    fits("a long snoozed row", InboxRow(store: store, call: lateCall), row)
    fits("snooze menu", SnoozePanel { _ in }, 248)

    store.selected = c.id
    for i in 0..<3 where i != 2 { c.select(i, 0) }
    c.select(1, 3); c.q[1].other = long + " " + long
    c.q[0].note = "Reuse the cluster the job queue already has, and tell support about it before the first deploy."
    c.q[0].drafted = true; c.q[0].noteBackup = ""
    c.threads[0] = [ChatMsg(mine: true, text: "Why?")]; c.threads[3] = c.threads[0]
    c.warnings = c.sourced([AnswerWarning(q: 0, text: "**This may not fit.** You said you did not want another service to run.", fixLabel: "Pick signed cookies instead")], "x", nil, c.q.indices.map { c.answerSignature($0) })
    for w in [CGFloat(700), 764, 940] {
        fits("review", ReviewTable(call: c, width: w), w)
        let cols = ReviewColumns(w - 56)
        expect(cols.question + cols.answer + cols.note + ReviewColumns.link + 3 * ReviewColumns.gap <= w - 55, "the columns add up at \(Int(w))")
        for i in 0..<4 { c.reviewEditing = [i]; fits("review row \(i + 1) open", ReviewRow(call: c, i: i, cols: cols), w - 56) }
        c.reviewEditing = []
        fits("note being written", ReviewNote(call: c, i: 0, writing: true), cols.note)
    }

    qs = (1...12).map { Question(question: "Is this question \($0) the right one to ask about the whole of the session store?", header: $0 == 2 ? long + long : "Question \($0)", multiSelect: false, options: [option("Yes"), option("No")]) }
    let many = openCall(store, makeRequest(qs, session: "many", title: "Many")).call
    for i in 0..<5 { many.q[i].flagged = true }
    let sheet = size(SendBackSheet(store: store, call: many, maxHeight: 512).frame(width: 560), 560)
    expect(sheet.width <= 560.5 && sheet.height <= 512.5, "sending twelve questions back stays in the window: \(sheet)")
    let few = size(SendBackSheet(store: store, call: c, maxHeight: 512).frame(width: 560), 560)
    expect(few.height < sheet.height - 100, "and is no taller than it needs: \(few)")

    for l in labFeatures { fits(l.title, LabRow(lab: LabItem(id: l.id, title: l.title, blurb: l.blurb, usesTokens: l.usesTokens, on: Labs.shared.binding(l)), open: true), 502) }
    let ids = labFeatures.map(\.id) + Lab.allCases.map(\.id)
    expect(LabsSettings().groups.flatMap { $0.items.map(\.id) }.sorted() == ids.sorted(), "Settings lists every lab once")
    expect(ids.allSatisfy { LabLine.known[$0] != nil }, "every lab has its short sentence")
    SettingsState.shared.labQuery = "Three reviewers"
    expect(LabsSettings().groups.flatMap { $0.items.map(\.id) } == ["Council"], "search finds a lab by its words")
    SettingsState.shared.labQuery = ""

    let small = CGSize(width: 1000, height: 560), r = RootView(store: store)
    for n in 0..<5 { _ = openCall(store, makeRequest(session: "z\(n)", title: "More \(n)")) }
    store.selected = c.id
    lay.agentsOpen = false; shot("around-strip", r, small)
    lay.agentsOpen = true; shot("around-agents", r, small)
    c.tab = 4; shot("around-review-small", r, small)
    c.reviewEditing = [0]; c.warnings = []; shot("around-review-open", r, CGSize(width: 1000, height: 1100)); c.reviewEditing = []
    NSApp.appearance = NSAppearance(named: .darkAqua)
    shot("around-review-dark", r, CGSize(width: 1000, height: 760))
    lay.agentsOpen = false
    store.selected = many.id; many.sendBackOpen = true; many.q[0].reason = "Ask about cost too."
    shot("around-sendback-dark", r, small)
    NSApp.appearance = NSAppearance(named: .aqua)
    shot("around-sendback", r, small)
    shot("around-snooze", SnoozePanel { _ in }.background(T.pop), CGSize(width: 248, height: 170))
    for s in SettingsSection.allCases {
        SettingsState.shared.section = s
        shot("around-settings-\(s)", SettingsView(), CGSize(width: 760, height: 1400))
    }
    NSApp.appearance = NSAppearance(named: .darkAqua)
    shot("around-settings-dark", SettingsView(), CGSize(width: 860, height: 640))
}
