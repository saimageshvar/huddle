import SwiftUI

/// Scores the options on what matters for this question; you set the weights and the ranking follows at once.
struct DecisionMatrix: LabFeature {
    let title = "Weigh it up"
    let blurb = "Scores every option on the four or five things that matter for this question. Say which ones matter to you and the best fit updates at once."
    let group = LabGroup.decide
    let usesTokens = true

    func view(_ slot: LabSlot) -> AnyView? {
        switch slot {
        case .tools(let c, let i) where c.request.questions[i].options.count > 1: return AnyView(MatrixButton(call: c, st: c.lab(Matrix.self), peek: c.peek, i: i))
        case .peek(let c, let i): return AnyView(MatrixPeek(call: c, st: c.lab(Matrix.self), i: i))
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
    @ObservedObject var peek: PeekState
    let i: Int
    var body: some View {
        LabButton(title: "Weigh it up", icon: "slider.horizontal.3", active: peek.side[i] == "DecisionMatrix") { press() }
            .help("Score the options, then say what matters to you")
    }

    func press() {
        call.openPeek(i, "DecisionMatrix")
        if st.rows[i] == nil, st.error[i] == nil { animate { st.build(call, i) } }
    }
}

struct MatrixPeek: View {
    @ObservedObject var call: CallModel
    @ObservedObject var st: Matrix
    let i: Int

    var body: some View {
        if let rows = st.rows[i] {
            let totals = Matrix.totals(rows, call.request.questions[i].options.count)
            let lead = Matrix.leaders(totals)
            VStack(alignment: .leading, spacing: 15) {
                VStack(alignment: .leading, spacing: 1) {
                    PeekTitle(headline(lead))
                    Text("Scored on what matters for this question").type(.meta).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
                }
                ForEach(totals.indices.sorted { totals[$0] == totals[$1] ? $0 < $1 : totals[$0] > totals[$1] }, id: \.self) { o in standing(o, totals[o], lead.contains(o)) }
                if lead.count == 1, call.live, !call.q[i].picked.contains(lead[0]) {
                    OutlineButton(title: "Pick \(lead[0] + 1)", icon: "checkmark") { animate { call.select(i, lead[0]) } }.accessibilityLabel("Pick option \(lead[0] + 1)")
                }
                Hairline()
                Text("How much does each one matter to you?").type(.small).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                ForEach(rows) { r in criterion(r) }
                Spacer(minLength: 0)
                Disclosure(title: "Show every score", open: st.detailed.contains(i)) { animate { if st.detailed.remove(i) == nil { st.detailed.insert(i) } } }
                if st.detailed.contains(i) { ForEach(rows) { r in scores(r) } }
            }.foregroundColor(T.ink).frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                PeekTitle("Weigh it up")
                if let e = st.error[i] { PeekRetry(text: e, title: "Try again", live: call.live) { animate { st.build(call, i) } } }
                else { BusyLine(text: "Scoring the options…") }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    func plain(_ o: Int) -> String { cleanLabel(call.request.questions[i].options[o].label).0 }
    func name(_ o: Int) -> String { "\(o + 1). \(plain(o))" }
    func numbers(_ list: [Int]) -> String {
        let n = list.map { "\($0 + 1)" }
        return n.count < 3 ? n.joined(separator: " and ") : n.dropLast().joined(separator: ", ") + " and " + n.last!
    }

    func headline(_ lead: [Int]) -> String {
        lead.isEmpty ? "Choose something that matters" : lead.count == 1 ? "Best fit: \(plain(lead[0]))" : "Tied: options " + numbers(lead)
    }

    func standing(_ o: Int, _ total: Double, _ leads: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(name(o)).type(.small).fontWeight(leads ? .semibold : .regular).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text(String(format: "%.1f", total)).type(.meta).monospacedDigit().foregroundColor(T.muted).fixedSize()
                    .help("Out of 10").accessibilityLabel(String(format: "%.1f of 10", total))
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(T.fill)
                    Capsule().fill(leads ? T.accent : T.accent.opacity(0.42)).frame(width: geo.size.width * total / 10)
                }
            }.frame(height: 5).accessibilityHidden(true)
        }.accessibilityElement(children: .combine)
    }

    func criterion(_ r: MatrixRow) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(r.name).type(.small).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Segments(values: MatrixRow.Weight.allCases, title: \.label, selection: Binding(get: { r.weight }, set: { v in withAnimation(Motion.quick) { st.rows[i]?[r.id].weight = v } }))
                    .accessibilityElement(children: .contain).accessibilityLabel("How much \(r.name) matters").disabled(!call.live)
                Spacer(minLength: 0)
                Text(r.best.isEmpty ? "All options do equally well" : "Best: " + numbers(r.best)).type(.tiny).foregroundColor(T.muted)
                    .multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    func scores(_ r: MatrixRow) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(r.name).type(.meta).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
            ForEach(r.scores.indices, id: \.self) { o in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(Int(r.scores[o].rounded()))").type(.meta).fontWeight(.semibold).monospacedDigit().frame(width: 18, alignment: .trailing)
                    Text(inlineMarkdown(name(o) + (r.why[o].isEmpty ? "" : ": " + r.why[o]))).type(.meta).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
                }.accessibilityElement(children: .combine)
            }
        }
    }
}
