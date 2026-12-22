import SwiftUI

/// Scores the options on what matters for this question; you set the weights and the ranking follows at once.
struct DecisionMatrix: LabFeature {
    let title = "Weigh it up"
    let blurb = "Scores every option on the four or five things that matter for this question. Drag the sliders to say how much each one matters to you and watch the ranking change."
    let group = LabGroup.decide
    let usesTokens = true

    func view(_ slot: LabSlot) -> AnyView? {
        switch slot {
        case .tools(let c, let i) where c.request.questions[i].options.count > 1: return AnyView(MatrixButton(call: c, st: c.lab(Matrix.self), i: i))
        case .answers(let c, let i): return AnyView(MatrixCard(call: c, st: c.lab(Matrix.self), i: i))
        default: return nil
        }
    }
}

struct MatrixRow: Identifiable { let id: Int; let name: String; let scores: [Double]; let why: [String]; var weight = 1.0 }

final class Matrix: LabState {
    @Published var rows: [Int: [MatrixRow]] = [:]
    @Published var busy = Set<Int>()
    @Published var error: [Int: String] = [:]

    func build(_ c: CallModel, _ i: Int) {
        guard busy.insert(i).inserted else { return }
        rows[i] = nil; error[i] = nil
        let n = c.request.questions[i].options.count
        let prompt = """
        Help the user weigh the \(n) options of Q\(i + 1). Choose the 4 or 5 criteria that really separate these options in this project (not generic ones where every option scores the same). Score every option on each from 0 (bad for the user) to 10 (good for the user), so a high score is always better: name each criterion so that high means good ("Easy to undo", not "Risk"). Check the code or transcript where a score depends on it. Give each score a reason of at most eight words.

        """ + c.checkContext(i)
        let schema: [String: Any] = ["type": "object", "required": ["criteria"], "properties": ["criteria": ["type": "array", "minItems": 3, "maxItems": 5, "items": [
            "type": "object", "required": ["name", "scores", "reasons"], "properties": [
                "name": ["type": "string", "description": "Two to four words; high is good."],
                "scores": ["type": "array", "items": ["type": "number"], "description": "One score per option, in order."],
                "reasons": ["type": "array", "items": ["type": "string"], "description": "One reason per option, in order."]]]]]]
        c.labCheck("matrix\(i)", prompt, schema: schema, reads: true, model: "sonnet") { [weak self] d, err in
            guard let self else { return }
            self.busy.remove(i)
            let list = (d?["criteria"] as? [[String: Any]] ?? []).enumerated().compactMap { k, x -> MatrixRow? in
                let s = (x["scores"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.doubleValue }
                guard let name = x["name"] as? String, s.count == n else { return nil }
                let why = x["reasons"] as? [String] ?? []
                return MatrixRow(id: k, name: name, scores: s.map { min(max($0, 0), 10) }, why: why.count == n ? why : Array(repeating: "", count: n))
            }
            if list.isEmpty { self.error[i] = err ?? "The scores did not match the options. Try again." } else { self.rows[i] = list }
        }
    }

    /// Weighted average per option, 0 to 10.
    static func totals(_ rows: [MatrixRow], _ n: Int) -> [Double] {
        let w = rows.map(\.weight).reduce(0, +)
        return (0..<n).map { o in w > 0 ? rows.map { $0.scores[o] * $0.weight }.reduce(0, +) / w : 0 }
    }
}

struct MatrixButton: View {
    let call: CallModel
    @ObservedObject var st: Matrix
    let i: Int
    var body: some View {
        LabButton(title: "Weigh it up", icon: "slider.horizontal.3", active: st.rows[i] != nil) { animate { st.build(call, i) } }
            .disabled(st.busy.contains(i)).help("Score the options, then set how much each thing matters to you")
    }
}

struct MatrixCard: View {
    @ObservedObject var call: CallModel
    @ObservedObject var st: Matrix
    let i: Int
    var body: some View {
        if st.busy.contains(i) { BusyLine(text: "Scoring the options…") }
        else if let e = st.error[i] { Text(e).font(.callout).foregroundColor(T.muted) }
        else if let rows = st.rows[i] {
            let opts = call.request.questions[i].options
            let totals = Matrix.totals(rows, opts.count)
            let order = opts.indices.sorted { totals[$0] == totals[$1] ? $0 < $1 : totals[$0] > totals[$1] }
            LabCardBox(icon: "slider.horizontal.3", title: "Weigh it up", onClose: { animate { st.rows[i] = nil } }) {
                HStack(spacing: 4) {
                    Spacer()
                    ForEach(opts.indices, id: \.self) { o in Text("\(o + 1)").font(.caption2.weight(.semibold)).frame(width: 24).foregroundColor(T.muted) }
                }
                ForEach(rows) { r in
                    HStack(spacing: 10) {
                        Text(r.name).font(.callout).frame(width: 130, alignment: .leading).lineLimit(2)
                        Slider(value: Binding(get: { r.weight }, set: { v in withAnimation(Motion.quick) { st.rows[i]?[r.id].weight = v } }), in: 0...3).controlSize(.small)
                            .accessibilityLabel("How much \(r.name) matters")
                        HStack(spacing: 4) {
                            ForEach(opts.indices, id: \.self) { o in
                                Text("\(Int(r.scores[o].rounded()))").font(.caption.monospacedDigit()).frame(width: 24, height: 20)
                                    .background(RoundedRectangle(cornerRadius: 4).fill(T.accent.opacity(0.06 + r.scores[o] / 10 * 0.34)))
                                    .help("\(o + 1). \(cleanLabel(opts[o].label).0): \(r.why[o])")
                            }
                        }
                    }
                }
                HStack { Text("Little").font(.caption2); Text("← how much it matters to you →").font(.caption2); Text("A lot").font(.caption2) }.foregroundColor(T.muted)
                Divider()
                ForEach(order, id: \.self) { o in
                    HStack(spacing: 10) {
                        Text("\(o + 1). \(cleanLabel(opts[o].label).0)").font(.callout).fontWeight(o == order.first ? .semibold : .regular).lineLimit(1).frame(width: 170, alignment: .leading)
                        GeometryReader { g in
                            RoundedRectangle(cornerRadius: 4).fill(o == order.first ? T.accent : T.accent.opacity(0.35)).frame(width: max(4, g.size.width * totals[o] / 10))
                        }.frame(height: 10)
                        Text(String(format: "%.1f", totals[o])).font(.caption.monospacedDigit()).foregroundColor(T.muted)
                    }
                }
                if let best = order.first, call.live, !call.q[i].picked.contains(best) {
                    LabButton(title: "Pick \(best + 1)", icon: "checkmark.circle") { animate { call.select(i, best) } }
                }
            }
        }
    }
}
