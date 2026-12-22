import SwiftUI

func testPreviewDiff() {
    turnOn("PreviewDiff")
    let r = alignLines(["a", "b", "c"], ["a", "x", "y", "c"])
    expect(r == [SideLine(left: "a", right: "a"), SideLine(left: "b", right: "x"), SideLine(left: nil, right: "y"), SideLine(left: "c", right: "c")], "aligned: \(r)")
    expect(alignLines([], ["a"]) == [SideLine(left: nil, right: "a")], "empty side")
    let a = (0..<400).map { "line \($0)" }, b = a.map { $0.hasSuffix("7") ? $0 + "!" : $0 }
    let rows = alignLines(a, b)
    expect(rows.compactMap(\.left) == a && rows.compactMap(\.right) == b, "nothing is lost on a long pair")
    let q = Question(question: "Which layout?", header: "Layout", multiSelect: false, options: [
        option("Tabs", "One pane.", preview: "+--------+\n| Tabs   |\n| Body   |\n+--------+"), option("Sidebar", "Two panes.", preview: "+--------+\n| Side | |\n| Body   |\n| Foot   |\n+--------+"), option("None")])
    expect(PreviewDiff.withPreview(q) == [0, 1], "only options with previews")
    shot("previewdiff", PreviewDiffPanel(q: q, pair: PairState(0, 1)), CGSize(width: 980, height: 300))
}
