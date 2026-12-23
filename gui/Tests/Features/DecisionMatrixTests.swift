import SwiftUI

func testDecisionMatrix() {
    turnOn("DecisionMatrix")
    let store = Store()
    let (c, _) = openCall(store)
    let st = c.lab(Matrix.self)
    if !live {
        OneShot.fake = { _ in ["criteria": [
            ["name": "Survives a restart", "scores": [9, 1, 0], "reasons": ["Kept in Redis", "Lost", "Lost"]],
            ["name": "Little to run", "scores": [3, 10, 10], "reasons": ["New service", "Nothing", "Nothing"]],
            ["name": "Broken row", "scores": [3], "reasons": ["x"]]]] }
    }
    st.build(c, 0)
    wait(110) { st.busy.isEmpty }
    expect(st.error[0] == nil, "no error: \(st.error[0] ?? "")")
    if live { for r in st.rows[0] ?? [] { print("  LIVE", r.name, r.scores, r.why) }; return }
    expect(st.rows[0]?.count == 2, "a row that does not cover every option is dropped")
    expect(Matrix.totals(st.rows[0]!, 3) == [6, 5.5, 5], "equal weights: \(Matrix.totals(st.rows[0]!, 3))")
    st.rows[0]![1].weight = .high
    let t = Matrix.totals(st.rows[0]!, 3)
    expect(t[1] > t[0] && Matrix.leaders(t) == [1], "a weight changes the best fit")
    st.rows[0]![0].weight = .skip; st.rows[0]![1].weight = .skip
    expect(Matrix.totals(st.rows[0]!, 3) == [0, 0, 0], "everything ignored is safe")
    expect(Matrix.leaders([0, 0, 0]).isEmpty && Matrix.leaders([5, 5, 1]) == [0, 1], "no best fit without weights, and a tie is a tie")
    expect(st.rows[0]![1].best == [1, 2], "a criterion names every option that does best")
    st.rows[0]![0].weight = .normal; st.rows[0]![1].weight = .high
    shot("matrix", RootView(store: store))
    st.detailed.insert(0)
    shot("matrix-scores", MatrixCard(call: c, st: st, i: 0).padding(12), CGSize(width: 330, height: 560))
}
