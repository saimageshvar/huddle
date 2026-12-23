import SwiftUI

/// Draws every screen of docs/design with the same words, so the two can be laid side by side.
/// HUDDLE_SHOTS=<dir> sh test.sh Look
func testLook() {
    OneShot.fake = { _ in nil }
    for f in labFeatures { Labs.shared.set(f, true) }
    for l in Lab.allCases { Labs.shared.set(l, true) }
    let lay = LayoutState.shared
    lay.ratio = 0.717; lay.agentsOpen = false
    defer { lay.zoomed = false; lay.agentsOpen = false; Labs.shared.allOff(); NSApp.appearance = NSAppearance(named: .aqua) }
    let usual = CGSize(width: 1180, height: 760), small = CGSize(width: 1000, height: 560)

    let store = Store(), c = designCall(store)
    let r = RootView(store: store)
    shot("s1_question", r, usual)
    NSApp.appearance = NSAppearance(named: .darkAqua)
    shot("s13_dark", r, usual)
    NSApp.appearance = NSAppearance(named: .aqua)

    c.openPeek(0, "DecisionMatrix"); shot("s4_weigh", r, usual)
    c.openPeek(0, "Council"); shot("s5_council", r, usual); c.closePeek(0)
    c.openPeek(0, "DecisionMap", centre: true); shot("s6_map", r, usual); c.closePeek(0)

    lay.zoomed = true; c.q[0].input = "/"
    let undone = c.threads[0]
    _ = c.perform("set_note", ["q": 1, "text": "Reuse the cluster the job queue already has.", "mode": "replace"])
    _ = c.perform("propose", ["kind": "send_answers"])
    shot("s8_chat", r, usual)
    c.threads[0] = undone; c.q[0].input = ""; lay.zoomed = false

    c.q[0].flagged = true; c.q[0].reason = "Ask about cost too."; c.sendBackOpen = true
    shot("s9_sendback", r, usual)
    c.sendBackOpen = false; c.q[0].flagged = false
    lay.agentsOpen = true; shot("s10_agents", r, usual); lay.agentsOpen = false

    let before = c.q[0], brief = c.brief
    c.brief = CallBrief(loading: false, hadPoints: true, hadStory: true)
    c.clear(0); c.select(0, 2); c.q[0].note = ""; c.q[0].previewOpen = 2; c.lab(Sureness.self).levels[0] = nil
    c.warnings = c.sourced([AnswerWarning(q: 0, text: "**This may not fit what you said.** You wanted to be able to sign someone out at once.", fixLabel: "Pick 1 instead")], "pushback", 0, c.q.indices.map { c.answerSignature($0) })
    shot("s3_preview", r, usual)
    c.warnings = []; c.q[0].previewOpen = nil
    c.clear(0); c.select(0, 3); c.q[0].other = "Redis, but only for sessions older than a day; newer ones stay in memory"
    let chat = c.threads[0]
    c.threads[0] = [ChatMsg(mine: true, text: "Would a mix of both work?"), ChatMsg(mine: false, text: "Yes. Keep new sessions in memory and move older ones to Redis.\n\nNote: Warn support before the first deploy.")]
    shot("s14_typing", r, usual)
    c.threads[0] = chat; c.q[0] = before; c.brief = brief; c.lab(Sureness.self).levels[0] = .leaning

    c.select(1, 0); c.select(1, 2)
    c.warnings = c.sourced([AnswerWarning(q: 0, text: "**Session storage may not be what you meant.** In the chat you said you did not want another service to run.", fixLabel: "Pick signed cookies")], "pushback", 0, c.q.indices.map { c.answerSignature($0) })
    c.tab = c.q.count; shot("s7_review", r, usual)
    c.warnings = []

    let wide = Store(), d = designCall(wide, small: true)
    for n in 0..<7 { _ = openCall(wide, makeRequest(session: "more\(n)", title: ["Price rounding", "Email retries", "Index build", "Login", "Export", "Search", "Billing"][n])) }
    wide.selected = d.id; d.tab = 1; d.select(1, 0); d.select(1, 2)
    shot("s2_choose_any", RootView(store: wide), small)

    shot("s12_empty", RootView(store: Store()), usual)
    SettingsState.shared.section = .labs
    shot("s11_labs", SettingsView(), CGSize(width: 900, height: 700))
    expect(c.answered(0) && c.answered(1) && !c.answered(2), "the sample call is as the design shows it")
}

/// The question on the design's screens, with every lab's result filled in.
func designCall(_ store: Store, small: Bool = false) -> CallModel {
    var qs = [
        Question(question: "How should SessionStore keep people signed in across deploys?\nEvery deploy signs everyone out. The store keeps sessions in memory today.", header: "Session storage", multiSelect: false, options: [
            option("Move sessions to the shared Redis cluster (Recommended)", "Survives restarts and works across servers. Adds a service the team has to run and watch."),
            option("Keep them in memory and drain connections first", "No new service. Slower deploys, and a crash still signs everyone out."),
            option("Signed cookies", "Nothing stored on the server. Signing someone out early gets harder.", preview: "session = sign(user_id, expires)\nset_cookie(session, http_only: true)")]),
        Question(question: "Which checks must pass before the change to SessionStore can be merged?", header: "Checks", multiSelect: true, options: [
            option("Run the whole test suite, including the slow end-to-end sign-in tests against a real Redis server (Recommended)", "About 25 minutes on CI. The only check that signs in, restarts and stays signed in."),
            option("Load-test the shared Redis cluster at today's peak", "Half a day to set up. Shows whether queue jobs slow down."),
            option("Lint and type check (Recommended)", "Two minutes. Catches typos, not behaviour."),
            option("Manual sign-in check on staging"),
            option("Security review of the session cookie", "Needs the security team, usually a day or two.")]),
        Question(question: "When do we ship it?", header: "Release", multiSelect: false, options: [option("This week"), option("Next release")]),
    ]
    if small { qs.append(Question(question: "Who should hear about it first?", header: "Who to tell", multiSelect: false, options: [option("Support"), option("Everyone")])) }
    _ = openCall(store, makeRequest(qs, session: "design", title: "Keep people signed in across every deploy", branch: "session-store-survives-deploys"))
    let c = store.calls.last!
    if !small {
        _ = openCall(store, makeRequest(session: "b", title: "Session cache"))
        _ = openCall(store, makeRequest(session: "c", title: "Checkout page", branch: "checkout-v2"))
        store.selected = c.id
    }
    c.select(0, 0)
    c.brief = CallBrief(loading: false, points: small ? [] : [(0, "The Redis cluster is sized for the job queue; sessions would double its memory use.")],
                        story: small ? nil : "You asked for deploys that do not sign people out. The agent traced it to SessionStore. It has not changed any code yet.", hadPoints: true, hadStory: true)
    if small { return c }
    c.q[0].note = "Reuse the cluster the job queue already has."
    c.cost = 0.42
    c.lab(Sureness.self).levels[0] = .leaning
    c.threads[0] = [
        ChatMsg(mine: true, text: "What happens to people who are signed in right now?"),
        ChatMsg(mine: false, text: "They are signed out once, at the switch. After that, sessions live in Redis.\n```huddle\n{\"confidence\":\"low\",\"dissent\":\"One more service can take sign-in down with it.\",\"chips\":[{\"label\":\"Pick 1 and add a note about memory\",\"say\":\"go\"},{\"label\":\"Compare the costs\",\"say\":\"x\"}]}\n```"),
    ]
    let votes = c.lab(CouncilVotes.self)
    votes.asked = [0]
    votes.votes[0] = [0: CouncilVote(picks: [0], reason: "The job queue already uses this cluster, so there is a pattern to copy.", worry: "The cluster is about to be retired."),
                      1: CouncilVote(picks: [2], reason: "If Redis is down, nobody can sign in.", worry: ""),
                      2: CouncilVote(picks: [0], reason: "The only option that fixes what the ticket reports.", worry: "")]
    c.lab(Matrix.self).rows[0] = [
        MatrixRow(id: 0, name: "People stay signed in after a crash", scores: [9, 2, 9], why: ["Kept outside the web process", "A crash still loses them", "Nothing to lose"]),
        MatrixRow(id: 1, name: "Little to run", scores: [4, 8, 10], why: ["One more use of the cluster", "Nothing new", "Nothing new"], weight: .high),
        MatrixRow(id: 2, name: "Can sign someone out", scores: [9, 9, 2], why: ["Delete the key", "Delete the entry", "Needs a block list"], weight: .skip)]
    c.lab(Missing.self).ideas[0] = [MissingIdea(answer: "Store sessions in the existing Postgres database", why: "Already backed up, and every server can reach it.", cost: "A little speed on each request.")]
    func e(_ t: String, _ tone: String, _ then: [[String: Any]] = []) -> [String: Any] { ["text": t, "tone": tone, "then": then] }
    c.lab(Maps.self).lanes[0] = Maps.lanes(qs[0], [
        ["option": 1, "effects": [e("People stay signed in through deploys", "good", [e("Fewer support tickets after each release", "good")]), e("The cluster holds twice as much", "bad", [e("Someone resizes it before the launch", "bad")])]],
        ["option": 2, "effects": [e("Deploys take ten minutes longer", "bad", [e("Teams batch releases, so each one is bigger", "bad")]), e("Nothing new to run", "good")]],
        ["option": 3, "effects": [e("No session data on the server", "good", [e("Signing someone out needs a block list", "bad")])]]])
    return c
}
