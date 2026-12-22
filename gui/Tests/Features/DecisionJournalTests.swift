import SwiftUI

func testDecisionJournal() {
    turnOn("DecisionJournal")
    let store = Store()
    let (c, _) = openCall(store)
    c.select(0, 0); c.q[0].note = "Use the cluster we have."
    store.respond(c, c.answerResponse())
    let (d, _) = openCall(store, makeRequest(cwd: "/tmp/other"))
    d.select(0, 1); d.select(1, 0); d.select(1, 2)
    store.respond(d, d.answerResponse())
    let (e, _) = openCall(store)
    e.q[1].flagged = true; e.q[1].reason = "Browser tests are gone."
    store.respond(e, e.sendBackResponse()!)
    let log = Decisions.shared
    expect(log.all.map(\.kind) == ["answer", "answer", "answer", "reframe"], "skipped questions are left out: \(log.all.map(\.kind))")
    log.load()
    expect(log.all.count == 4 && log.all[0].note == "Use the cluster we have.", "read back from disk")
    let s = JournalStats(log.all)
    expect(s.withTag == 2 && s.agreed == 1, "one of two went with the agent")
    let st = JournalState(); st.query = "browser lint"
    expect(st.shown(log.all).count == 1, "every word has to match")
    st.query = ""; st.repo = "other"
    expect(st.shown(log.all).count == 2, "by repo")
    let md = journalMarkdown([log.all[0]])
    expect(md.contains("**Decided:** Redis") && md.contains("Not chosen: In memory; Delete the cache"), md)
    shot("journal", JournalView(), CGSize(width: 900, height: 560))
    log.remove(log.all[0].id); log.load()
    expect(log.all.count == 3, "forgets one")
    let mode = (try? FileManager.default.attributesOfItem(atPath: Decisions.path))?[.posixPermissions] as? Int
    expect(mode == 0o600, "private to you")
    turnOn()
    let (f, _) = openCall(store); f.select(0, 0); store.respond(f, f.answerResponse())
    expect(log.all.count == 3, "records nothing while the lab is off")
}
