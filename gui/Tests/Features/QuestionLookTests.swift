import SwiftUI

/// The question's column at its narrowest, with long text and every lab on.
func testQuestionLook() {
    OneShot.fake = { _ in nil }
    for f in labFeatures { Labs.shared.set(f, true) }
    for l in Lab.allCases { Labs.shared.set(l, true) }
    defer { Labs.shared.allOff(); NSApp.appearance = NSAppearance(named: .aqua) }
    let store = Store()
    let long = "A question name that goes on for far too long"
    var qs = (1...4).map { n in
        Question(question: "How should `SessionStore` keep people signed in across deploys and every restart?\nMore about it.", header: "\(long) \(n)", multiSelect: n == 2, options: [
            option("Move all of the sessions to the shared Redis cluster that the job queue already uses (Recommended)", "Survives restarts and works across servers.", preview: "session = sign(user_id, expires)\nset_cookie(session)"),
            option("Cookies (Recommended)", "Nothing on the server."), option("Neither")])
    }
    let (c, _) = openCall(store, makeRequest(qs, title: long + long, branch: "feature/" + long))
    let votes = c.lab(CouncilVotes.self)
    votes.asked = [0]
    votes.votes[0] = [0: CouncilVote(picks: [0, 1], reason: "", worry: ""), 1: CouncilVote(picks: [0], reason: "", worry: ""), 2: CouncilVote(picks: [0], reason: "", worry: "")]
    for i in 0..<3 { c.select(i, 0); c.q[i].note = "Reuse the cluster the job queue already has, and tell support about it before the first deploy." }
    c.warnings = c.sourced((0..<4).map { AnswerWarning(q: $0, text: "**This may not fit.** You said you did not want another service to run.", fixLabel: "Pick cookies instead") }, "x", nil, c.q.indices.map { c.answerSignature($0) })

    func size<V: View>(_ v: V, _ width: CGFloat) -> CGSize { NSHostingController(rootView: v).sizeThatFits(in: CGSize(width: width, height: 10_000)) }
    func fits<V: View>(_ name: String, _ v: V, _ width: CGFloat = LayoutState.questionMin) {
        let got = size(v, width).width
        expect(got <= width + 0.5, "\(name) needs \(Int(got)) of \(Int(width))")
    }
    let inner = LayoutState.questionMin - 16
    fits("header", QuestionHeader(store: store, call: c))
    fits("tabs", QuestionTabs(call: c))
    expect(size(QuestionTabs(call: c), 320).height < 40, "four long names stay on one row")
    for t in 0...4 { c.tab = t; fits("tabs with \(t) open", QuestionTabs(call: c)) }
    c.tab = 0
    for oi in 0..<3 { fits("option \(oi + 1)", OptionCard(call: c, i: 0, oi: oi, compact: true), inner) }
    c.select(1, 3); c.q[1].other = long + long
    fits("own answer", OtherCard(call: c, i: 1), inner)
    fits("warning", WarningList(call: c, i: 0), inner)
    fits("bottom bar", BottomBar(store: store, call: c, i: 0, width: 320))
    fits("note", NoteBox(call: c, i: 0), 288)
    c.q[0].drafted = true; c.q[0].noteBackup = ""
    fits("drafted note", NoteBox(call: c, i: 0), 288)
    c.q[0].drafted = false; c.q[0].draftStatus = "Nothing to pass on from this discussion yet."
    fits("draft error", NoteBox(call: c, i: 0), 288)
    c.q[0].draftStatus = nil
    fits("bigger chat's header", ZoomHeader(store: store, call: c), 330)
    fits("bigger chat's note", ZoomNote(store: store, call: c, i: 0), 330)

    c.q[3].note = ""
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 288, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let h = NSHostingView(rootView: NoteBox(call: c, i: 3).frame(width: 288, height: 300))
    w.contentView = h
    func noteHeight() -> CGFloat { wait(0.3); return AppDelegate.field("q3.note", in: h)?.enclosingScrollView?.frame.height ?? 0 }
    let one = noteHeight()
    c.q[3].note = "Two lines of text,\nto be exact"
    let two = noteHeight()
    c.q[3].note = String(repeating: "word ", count: 400)
    let full = noteHeight()
    expect(one > 30 && one < 40 && two > one + 10 && full > 150 && full <= 200, "the note grows from one line and stops: \(one), \(two), \(full)")
    w.contentView = nil

    c.clear(0); c.q[0].previewOpen = nil
    for (width, compact) in [(CGFloat(304), true), (CGFloat(780), false)] {
        for oi in 0..<3 {
            let row = OptionCard(call: c, i: 0, oi: oi, compact: compact)
            let still = size(row, width).height
            c.kbFocus[0] = oi
            expect(abs(size(row, width).height - still) < 0.5, "option \(oi + 1) keeps its height with the focus at \(Int(width))")
            c.kbFocus[0] = nil
            expect(abs(size(OptionCard(call: c, i: 0, oi: oi, compact: compact, hover: Flag(true)), width).height - still) < 0.5, "and on hover")
        }
    }

    c.select(0, 0)
    c.brief = CallBrief(loading: false, points: [(0, "The Redis cluster is sized for the job queue; sessions would double its memory use.")], hadPoints: true, hadStory: true)
    shot("question-narrow", QuestionColumn(store: store, call: c, i: 0, width: 320), CGSize(width: 320, height: 1000))
    shot("question-smallest", QuestionColumn(store: store, call: c, i: 0, width: 320), CGSize(width: 320, height: 560))
    c.tab = 1; shot("question-own", QuestionColumn(store: store, call: c, i: 1, width: 320), CGSize(width: 320, height: 760)); c.tab = 0
    c.kbFocus[0] = 1; c.q[0].draftStatus = "Nothing to pass on from this discussion yet."
    NSApp.appearance = NSAppearance(named: .darkAqua)
    shot("question-middle-dark", QuestionColumn(store: store, call: c, i: 0, width: 560), CGSize(width: 560, height: 760))
    NSApp.appearance = NSAppearance(named: .aqua)
    let lay = LayoutState.shared
    lay.questionCollapsed = true; shot("question-folded", DetailView(store: store, call: c), CGSize(width: 952, height: 560)); lay.questionCollapsed = false
    lay.chatCollapsed = true; shot("question-chat-folded", DetailView(store: store, call: c), CGSize(width: 952, height: 560)); lay.chatCollapsed = false
    c.flash = "Press Esc again to dismiss this question"
    shot("question-toast", DetailView(store: store, call: c), CGSize(width: 952, height: 560))
    c.flash = nil
    let pic = NSImage(size: NSSize(width: 300, height: 200), flipped: false) { r in NSColor.systemTeal.setFill(); r.fill(); return true }
    let path = huddleHome + "/pic.png"
    try? NSBitmapImageRep(data: pic.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    c.addImage(try! Data(contentsOf: URL(fileURLWithPath: path)), "q0.note"); c.bigImage = path
    shot("question-picture", DetailView(store: store, call: c), CGSize(width: 952, height: 560))
    c.bigImage = nil
    c.state = .cancelled
    shot("question-closed", QuestionColumn(store: store, call: c, i: 0, width: 560), CGSize(width: 560, height: 760))

    qs = [qs[0]]
    let (d, _) = openCall(store, makeRequest(qs, session: "single"))
    for w in [CGFloat(320), 560] {
        fits("one question at \(Int(w))", BottomBar(store: store, call: d, i: 0, width: w), w)
        shot("question-single-\(Int(w))", QuestionColumn(store: store, call: d, i: 0, width: w), CGSize(width: w, height: 560))
    }
}
