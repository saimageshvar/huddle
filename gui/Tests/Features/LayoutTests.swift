import SwiftUI

/// Every lab on and full of long, realistic text, at the sizes the window allows.
func testLayout() {
    OneShot.fake = { _ in nil }
    for f in labFeatures { Labs.shared.set(f, true) }
    for l in Lab.allCases { Labs.shared.set(l, true) }
    let lay = LayoutState.shared
    let ratio = lay.ratio
    defer { lay.ratio = ratio; lay.zoomed = false; Labs.shared.allOff() }
    let store = Store()
    let c = busyCall(store)
    let small = CGSize(width: 1000, height: 560), usual = CGSize(width: 1180, height: 760)

    /// The question pane's inside width: 320 at its narrowest, less the padding.
    let narrow: CGFloat = LayoutState.questionMin - 40
    func fits<V: View>(_ name: String, _ width: CGFloat, _ v: V) {
        let got = NSHostingController(rootView: v).sizeThatFits(in: CGSize(width: width, height: 10_000)).width
        expect(got <= width + 1, "\(name) needs \(Int(got)) of \(Int(width))")
    }
    fits("option with nothing picked", narrow, OptionCard(call: c, i: 1, oi: 0, compact: true))
    c.select(2, 0)
    fits("last question's option", narrow, OptionCard(call: c, i: 2, oi: 0, compact: true))
    c.clear(2)
    for oi in c.request.questions[0].options.indices { fits("option \(oi + 1)", narrow, OptionCard(call: c, i: 0, oi: oi, compact: true)) }
    fits("lab buttons", narrow, LabToolRow(call: c, i: 0))
    let peek = LayoutState.chatMin - 36
    fits("council", peek, CouncilPeek(call: c, st: c.lab(CouncilVotes.self), i: 0))
    fits("weigh it up", peek, MatrixPeek(call: c, st: c.lab(Matrix.self), i: 0))
    c.lab(Matrix.self).detailed = [0]
    c.lab(Matrix.self).rows[0]![0].weight = .skip; c.lab(Matrix.self).rows[0]![1] = MatrixRow(id: 1, name: "Little to run", scores: [4, 10, 8], why: ["", "", ""])
    fits("weigh it up with a long winner", peek, MatrixPeek(call: c, st: c.lab(Matrix.self), i: 0))
    fits("every score", peek, MatrixPeek(call: c, st: c.lab(Matrix.self), i: 0))
    c.lab(Matrix.self).detailed = []
    fits("something else", narrow, OtherCard(call: c, i: 0))
    fits("what's missing", peek, MissingPeek(call: c, st: c.lab(Missing.self), i: 0))
    fits("how sure", narrow, SurePicker(call: c, st: c.lab(Sureness.self), i: 0))
    fits("plain words", narrow, PlainToggle(call: c, st: c.lab(Plain.self), i: 0))
    fits("warnings", narrow, WarningList(call: c, i: 0))
    fits("suggested note", narrow, GhostNoteView(call: c, i: 0))
    fits("note", narrow, NoteBox(call: c, i: 0))
    let chat = LayoutState.chatMin - 32
    fits("you should know", chat, BriefCard(call: c, i: 0))
    for (n, m) in c.threads[0].enumerated() { fits("message \(n + 1)", chat, MsgView(call: c, i: 0, msg: m)) }
    fits("chat header", LayoutState.chatMin, ChatPane(call: c, i: 0).header)
    c.q[0].input = "/"
    fits("slash commands", LayoutState.chatMin, SlashPalette(call: c, i: 0))
    c.q[0].input = ""
    fits("story", LayoutState.chatMin, StoryHeader(call: c))
    fits("inbox row", 250, InboxRow(store: store, call: c))
    fits("header", small.width - 251, DetailView(store: store, call: c).header)

    let r = RootView(store: store)
    for (name, at) in [("narrow-question", 0.1), ("narrow-chat", 0.95), ("even", 0.56)] {
        lay.ratio = at
        shot("fit-\(name)", r, small)
        shot("fit-\(name)-tall", r, CGSize(width: 1000, height: 2400))
    }
    shot("fit-usual", r, usual)
    lay.zoomed = true
    shot("fit-zoomed", r, small)
    shot("fit-zoomed-tall", r, CGSize(width: 1000, height: 2400))
    lay.zoomed = false
    c.tab = c.q.count
    shot("fit-review", r, CGSize(width: 1000, height: 1200))
    c.tab = 0; lay.ratio = 0.95
    NSApp.appearance = NSAppearance(named: .darkAqua)
    c.openPeek(0, "Council"); shot("fit-council-dark", r, small)
    c.openPeek(0, "DecisionMatrix"); shot("fit-weigh-dark", r, small)
    c.openPeek(0, "DecisionMap", centre: true); shot("fit-map-dark", r, small)
    NSApp.appearance = NSAppearance(named: .aqua)
    let lanes = c.lab(Maps.self).lanes[0]!
    c.lab(Maps.self).lanes[0] = (0..<4).flatMap { n in lanes.map { MapLane(id: $0.id + n * 3, name: $0.name, effects: $0.effects + $0.effects) } }
    shot("fit-map-long", r, small)
    c.lab(Maps.self).lanes[0] = lanes
    lay.agentsOpen = true; shot("fit-map-agents", r, small); lay.agentsOpen = false
    c.peek.centre[0] = nil
    c.lab(Matrix.self).detailed = [0]
    shot("fit-weigh-tall", r, CGSize(width: 1000, height: 1200))
    c.openPeek(0, "Council"); shot("fit-council-tall", r, CGSize(width: 1000, height: 1200))
    c.openPeek(0, "MissingOption"); shot("fit-missing", r, small)
    let idea = c.lab(Missing.self).ideas[0]![0], old = c.q[0]
    c.lab(Missing.self).use(c, 0, idea); c.lab(CouncilVotes.self).votes[0]![1] = nil
    c.lab(Matrix.self).rows[0] = [0, 1, 2].map { MatrixRow(id: $0, name: "People stay signed in after a crash or a restart", scores: [5, 5, 5], why: ["", "", ""]) }
    c.openPeek(0, "Council"); shot("fit-council-busy", r, small)
    c.openPeek(0, "DecisionMatrix"); shot("fit-weigh-tied", r, small)
    c.openPeek(0, "MissingOption"); c.q[0] = old
    lay.zoomed = true; shot("fit-missing-zoomed", r, small); lay.zoomed = false
    c.closePeek(0)
}

/// A question with long wording, an answer, a chat, and every lab's result filled in.
func busyCall(_ store: Store) -> CallModel {
    let qs = [
        Question(question: "How should `SessionStore` keep people signed in across deploys?\nAP-51234 reports that every deploy signs everyone out. The store keeps sessions in memory today.", header: "Session storage", multiSelect: false, options: [
            option("Move sessions to the shared Redis cluster (Recommended)", "Survives restarts and works across servers. Adds a service the team has to run and watch."),
            option("Keep them in memory and drain connections before each deploy", "No new service. Slower deploys, and a crash still signs everyone out."),
            option("Signed cookies", "Nothing stored on the server. Signing someone out early gets harder.", preview: "session = sign(user_id, expires)\nset_cookie(session)")]),
        Question(question: "Which checks run before merge?", header: "Checks", multiSelect: true, options: [option("Lint"), option("Unit tests"), option("Browser tests")]),
        Question(question: "When do we ship it?", header: "Release", multiSelect: false, options: [option("This week"), option("Next release")]),
    ]
    _ = openCall(store, makeRequest(qs, title: "Keep people signed in across every deploy and restart", branch: "feature/AP-51234-session-store-survives-deploys"))
    let c = store.calls.last!
    c.select(0, 0)
    c.q[0].note = "Reuse the cluster the job queue already has."
    c.q[0].drafted = true; c.q[0].noteBackup = ""
    c.q[1].note = "Run the browser tests nightly too."
    c.cost = 0.42
    c.brief = CallBrief(loading: false, points: [(0, "The Redis cluster in `config/redis.yml` is sized for the job queue; sessions would double its memory use."), (0, "Cookies cannot be revoked before they expire.")],
                        story: "You asked for deploys that do not sign people out. The agent traced it to `SessionStore`, which lives in the web process. It has not changed any code yet. The ticket asks for a fix this week, and the team turned down a second database in March, so the options below reuse what is already running.", hadPoints: true, hadStory: true)
    c.threads[0] = [
        ChatMsg(mine: true, text: "What happens to people who are signed in right now?"),
        ChatMsg(mine: false, text: "They are signed out once, at the switch. After that sessions live in `gui/App/Labs.swift:12`.\n\nNote: Warn support before the first deploy.\nPICK: Q1 1\n```huddle\n{\"confidence\":\"low\",\"dissent\":\"One more service can take sign-in down with it.\",\"chips\":[{\"label\":\"Select the shared Redis cluster and add a note about the job queue\",\"say\":\"go\"},{\"label\":\"Compare the costs\",\"say\":\"x\"},{\"label\":\"Pick cookies\",\"tool\":\"select_options\"}]}\n```"),
    ]
    c.lastChatQ = 0
    expect(c.perform("set_note", ["q": 2, "text": "Run the browser tests nightly too.", "mode": "replace"]).ok, "the assistant can write a note")
    expect(c.perform("select_options", ["q": 3, "options": ["1"]]).ok, "and pick")
    c.clear(2)
    let w = AnswerWarning(q: 0, text: "In the chat you said you did not want another service to run, but this option adds the shared Redis cluster.", fixLabel: "Pick signed cookies instead")
    c.warnings = c.sourced([w], "pushback", 0, c.q.indices.map { c.answerSignature($0) })

    let votes = c.lab(CouncilVotes.self)
    votes.asked = [0]
    votes.votes[0] = [0: CouncilVote(picks: [0], reason: "The job queue already uses this cluster, so there is a client and a pattern to copy.", worry: "If the cluster is about to be retired."),
                      1: CouncilVote(picks: [2], reason: "If Redis is down nobody can sign in.", worry: ""), 2: CouncilVote(picks: [0], reason: "It is the only option that fixes what the ticket reports.", worry: "")]
    let m = c.lab(Matrix.self)
    m.rows[0] = [MatrixRow(id: 0, name: "People stay signed in after a crash", scores: [9, 2, 9], why: ["Kept outside the web process", "A crash still loses them", "Nothing to lose"]),
                 MatrixRow(id: 1, name: "Little to run", scores: [4, 8, 10], why: ["One more use of the cluster", "Nothing new", "Nothing new"], weight: .high),
                 MatrixRow(id: 2, name: "Can sign someone out", scores: [9, 9, 2], why: ["Delete the key", "Delete the entry", "Needs a block list"], weight: .skip)]
    c.lab(Missing.self).ideas[0] = [MissingIdea(answer: "Store sessions in the existing Postgres database", why: "It is already backed up and every server can reach it.", cost: "A little speed on each request.")]
    c.lab(Sureness.self).levels[0] = .leaning
    func e(_ t: String, _ tone: String, _ then: [[String: Any]] = []) -> [String: Any] { ["text": t, "tone": tone, "then": then] }
    c.lab(Maps.self).lanes[0] = Maps.lanes(qs[0], [
        ["option": 1, "effects": [e("People stay signed in through deploys", "good", [e("Fewer support tickets after each release", "good")]), e("The cluster holds twice as much", "bad", [e("Someone has to resize it before the launch", "bad"), e("Costs go up a little", "neutral")])]],
        ["option": 2, "effects": [e("Deploys take ten minutes longer", "bad"), e("Nothing new to run", "good")]],
        ["option": 3, "effects": [e("No session data on the server", "good", [e("Signing someone out needs a block list", "bad")])]]])
    if let z = Labs.shared.active.first(where: { $0.id == "Snooze" }) as? Snooze { z.put(store, c, until: Date().addingTimeInterval(3600)); store.selected = c.id }
    return c
}
