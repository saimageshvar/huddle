import SwiftUI

/// Scores the options on what matters for this question; you set the weights and the ranking follows at once.
struct DecisionMatrix: LabFeature {
    let title = "Weigh it up"
    let blurb = "Scores every option on the four or five things that matter for this question. Say which ones matter to you and the best fit updates at once."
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

struct MatrixRow: Identifiable {
    enum Weight: Double, CaseIterable {
        case skip = 0, normal = 1, high = 3
        var label: String { self == .skip ? "Ignore" : self == .normal ? "Some" : "A lot" }
    }
    let id: Int
    let name: String
    let scores: [Double]
    let why: [String]
    var weight = Weight.normal

    /// The options that do best here; empty when they all score the same.
    var best: [Int] {
        let top = scores.max() ?? 0
        return scores.allSatisfy { $0 == top } ? [] : scores.indices.filter { scores[$0] == top }
    }
}

final class Matrix: LabState {
    @Published var rows: [Int: [MatrixRow]] = [:]
    @Published var busy = Set<Int>()
    @Published var error: [Int: String] = [:]
    @Published var detailed = Set<Int>()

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

    /// The options in front; empty when nothing is set to matter.
    static func leaders(_ totals: [Double]) -> [Int] {
        let top = totals.max() ?? 0
        return top > 0 ? totals.indices.filter { top - totals[$0] < 0.05 } : []
    }

    /// Weighted average per option, 0 to 10.
    static func totals(_ rows: [MatrixRow], _ n: Int) -> [Double] {
        let w = rows.map(\.weight.rawValue).reduce(0, +)
        return (0..<n).map { o in w > 0 ? rows.map { $0.scores[o] * $0.weight.rawValue }.reduce(0, +) / w : 0 }
    }
}

struct MatrixButton: View {
    let call: CallModel
    @ObservedObject var st: Matrix
    let i: Int
    var body: some View {
        LabButton(title: "Weigh it up", icon: "slider.horizontal.3", active: st.rows[i] != nil) { animate { st.build(call, i) } }
            .disabled(st.busy.contains(i)).help("Score the options, then say what matters to you")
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
            let totals = Matrix.totals(rows, call.request.questions[i].options.count)
            let lead = Matrix.leaders(totals)
            LabCardBox(icon: "slider.horizontal.3", title: headline(lead), onClose: { animate { st.rows[i] = nil } }) {
                ranking(totals, lead)
                if lead.count == 1, call.live, !call.q[i].picked.contains(lead[0]) {
                    LabButton(title: "Pick option \(lead[0] + 1)", icon: "checkmark.circle") { animate { call.select(i, lead[0]) } }
                }
                Divider().padding(.vertical, 2)
                Text("How much does each one matter to you?").font(.callout.weight(.semibold))
                ForEach(rows) { r in criterion(r) }
                LinkButton(title: st.detailed.contains(i) ? "Hide the scores" : "Show every score") {
                    animate { if st.detailed.remove(i) == nil { st.detailed.insert(i) } }
                }
            }
        }
    }

    func name(_ o: Int) -> String { "\(o + 1). \(cleanLabel(call.request.questions[i].options[o].label).0)" }

    func headline(_ lead: [Int]) -> String {
        lead.isEmpty ? "Choose something that matters" : lead.count == 1 ? "Best fit: \(name(lead[0]))" : "Tied: options " + lead.map { "\($0 + 1)" }.joined(separator: " and ")
    }

    func ranking(_ totals: [Double], _ lead: [Int]) -> some View {
        let order = totals.indices.sorted { totals[$0] == totals[$1] ? $0 < $1 : totals[$0] > totals[$1] }
        return ViewThatFits(in: .horizontal) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(order, id: \.self) { o in
                    HStack(spacing: 10) { label(o, lead).fixedSize(); Spacer(minLength: 4); bar(totals[o], lead.contains(o)) }.accessibilityElement(children: .combine)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                ForEach(order, id: \.self) { o in
                    VStack(alignment: .leading, spacing: 3) { label(o, lead).fixedSize(horizontal: false, vertical: true); bar(totals[o], lead.contains(o)) }.accessibilityElement(children: .combine)
                }
            }
        }
    }

    func label(_ o: Int, _ lead: [Int]) -> some View { Text(name(o)).font(.callout).fontWeight(lead.contains(o) ? .semibold : .regular) }

    func bar(_ total: Double, _ leads: Bool) -> some View {
        HStack(spacing: 10) {
            ZStack(alignment: .leading) {
                Capsule().fill(T.accent.opacity(0.1))
                Capsule().fill(leads ? T.accent : T.accent.opacity(0.4)).frame(width: 90 * total / 10)
            }.frame(width: 90, height: 8)
            Text(String(format: "%.1f of 10", total)).font(.caption.monospacedDigit()).foregroundColor(T.muted).frame(width: 58, alignment: .trailing)
        }
    }

    func criterion(_ r: MatrixRow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            FlowRow(spacing: 8) {
                Text(r.name).font(.callout.weight(.medium)).padding(.vertical, 2)
                Picker("How much \(r.name) matters", selection: Binding(get: { r.weight }, set: { v in withAnimation(Motion.quick) { st.rows[i]?[r.id].weight = v } })) {
                    ForEach(MatrixRow.Weight.allCases, id: \.self) { Text($0.label).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().controlSize(.small).fixedSize()
            }
            if st.detailed.contains(i) {
                ForEach(r.scores.indices, id: \.self) { o in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(Int(r.scores[o].rounded()))").font(.caption.monospacedDigit().weight(.semibold)).frame(width: 18, alignment: .trailing)
                        Text(inlineMarkdown(name(o) + (r.why[o].isEmpty ? "" : ": " + r.why[o]))).font(.caption).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                Text(inlineMarkdown(r.best.isEmpty ? "All options do equally well" : r.best.count == 1 ? "Best: \(name(r.best[0]))" + (r.why[r.best[0]].isEmpty ? "" : ". " + r.why[r.best[0]])
                     : "Best: options " + r.best.map { "\($0 + 1)" }.joined(separator: " and ")))
                    .font(.caption).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
            }
        }.opacity(r.weight == .skip ? 0.55 : 1).padding(.vertical, 2)
    }
}
