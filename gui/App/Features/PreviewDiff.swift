import SwiftUI

/// Two options' previews side by side, with the lines that differ marked.
struct PreviewDiff: LabFeature {
    let title = "Compare previews"
    let blurb = "When options come with previews, puts any two side by side and marks the lines that differ, so you do not have to flip between them. No model call."
    let group = LabGroup.understand

    static func withPreview(_ q: Question) -> [Int] { q.options.indices.filter { !(q.options[$0].preview ?? "").isEmpty } }

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .tools(let c, let i) = slot, PreviewDiff.withPreview(c.request.questions[i]).count > 1 else { return nil }
        return AnyView(PreviewDiffButton(q: c.request.questions[i]))
    }
}

struct SideLine: Equatable { var left: String?; var right: String?; var same: Bool { left == right } }

/// Lines up two texts: equal lines share a row, and a run of removed lines sits beside the run that replaced it.
func alignLines(_ a: [String], _ b: [String]) -> [SideLine] {
    let d = b.difference(from: a)
    let gone = Set(d.removals.map { if case .remove(let o, _, _) = $0 { return o }; return -1 })
    let new = Set(d.insertions.map { if case .insert(let o, _, _) = $0 { return o }; return -1 })
    var out: [SideLine] = []
    var i = 0, j = 0
    while i < a.count || j < b.count {
        var l: [String] = [], r: [String] = []
        while i < a.count, gone.contains(i) { l.append(a[i]); i += 1 }
        while j < b.count, new.contains(j) { r.append(b[j]); j += 1 }
        for k in 0..<max(l.count, r.count) { out.append(SideLine(left: k < l.count ? l[k] : nil, right: k < r.count ? r[k] : nil)) }
        if i < a.count, j < b.count { out.append(SideLine(left: a[i], right: b[j])); i += 1; j += 1 }
    }
    return out
}

final class PairState: ObservableObject { @Published var a: Int; @Published var b: Int; init(_ a: Int, _ b: Int) { self.a = a; self.b = b } }

struct PreviewDiffButton: View {
    let q: Question
    @StateObject private var pair: PairState
    init(q: Question) {
        self.q = q
        let p = PreviewDiff.withPreview(q)
        _pair = StateObject(wrappedValue: PairState(p[0], p[1]))
    }
    var body: some View {
        LabPopover(title: "Compare previews", icon: "rectangle.split.2x1", help: "Two previews side by side") { PreviewDiffPanel(q: q, pair: pair).frame(width: 980, height: 540) }
    }
}

struct PreviewDiffPanel: View {
    let q: Question
    @ObservedObject var pair: PairState
    var body: some View {
        let rows = alignLines(lines(pair.a), lines(pair.b))
        let changed = rows.filter { !$0.same }.count
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                picker($pair.a)
                picker($pair.b)
            }.padding(12)
            Text(changed == 0 ? "These two previews are the same." : changed == 1 ? "1 line differs" : "\(changed) lines differ").font(.caption).foregroundColor(T.muted).padding(.bottom, 8)
            Divider()
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                        HStack(alignment: .top, spacing: 0) { cell(r.left, r.same); Rectangle().fill(T.border).frame(width: 1); cell(r.right, r.same) }.fixedSize(horizontal: false, vertical: true)
                    }
                }.padding(.vertical, 6).textSelection(.enabled)
            }
        }
    }

    func lines(_ o: Int) -> [String] { (q.options[o].preview ?? "").components(separatedBy: "\n") }

    func picker(_ s: Binding<Int>) -> some View {
        Picker("", selection: s) { ForEach(PreviewDiff.withPreview(q), id: \.self) { o in Text("\(o + 1). \(cleanLabel(q.options[o].label).0)").tag(o) } }
            .labelsHidden().frame(maxWidth: .infinity)
    }

    func cell(_ t: String?, _ same: Bool) -> some View {
        Text(t.map { $0.isEmpty ? " " : $0 } ?? " ").font(.system(.callout, design: .monospaced))
            .padding(.horizontal, 10).padding(.vertical, 1).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(t == nil ? Color.primary.opacity(0.04) : same ? Color.clear : T.accent.opacity(0.14))
    }
}
