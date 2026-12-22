import SwiftUI

func testLearnRules() {
    turnOn("LearnRules")
    let st = Habits.shared
    func d(_ q: String, _ a: String, _ note: String = "") -> Decision { Decision(time: 0, session: "s", title: "t", repo: "shop", branch: "", cwd: "", header: "Choice", question: q, options: [a, "Other way"], picked: [0], recommended: 1, answer: a, note: note, seconds: 5, kind: "answer") }
    Decisions.shared.append([d("Add a queue service?", "Use the database we have", "No new services."), d("Add Redis for caching?", "Keep it in Postgres", "One less thing to run."), d("Split into two services?", "Keep one app"),
                             d("How to land the refactor?", "Small steps behind a flag"), d("Migrate all rows at once?", "In small batches"), d("Button colour?", "Blue")])
    if !live { OneShot.fake = { _ in ["rules": [["rule": "Avoid new services; use what we already run.", "answers": [1, 2, 3]], ["rule": "Make buttons blue.", "answers": [6]], ["rule": "Bad index", "answers": [1, 99]]]] } }
    st.look()
    wait(90) { !st.busy }
    expect(st.error == nil, "no error: \(st.error ?? "")")
    if live { for h in st.found ?? [] { print("  LIVE", h.rule, h.evidence) }; return }
    expect(st.found?.count == 1, "one answer is not a habit")
    shot("habits", HabitsPanel(st: st, seen: 6), CGSize(width: 460, height: 190))
    st.keep(st.found![0])
    expect(Rules.shared.list == ["Avoid new services; use what we already run."], "kept in My rules")
    let mine = try? String(contentsOfFile: Rules.path, encoding: .utf8)
    expect(mine?.contains("Avoid new services") == true, "and on disk")
}
