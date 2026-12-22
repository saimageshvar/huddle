import SwiftUI

/// An answer that depends on something the agent can check for itself.
struct IfThen: LabFeature {
    let title = "It depends"
    let blurb = "Build an answer like \"if the table has over a million rows, option 2, otherwise option 1\". The agent checks which case holds, so you do not have to look it up first."
    let group = LabGroup.decide

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .tools(let c, let i) = slot, c.request.questions[i].options.count > 1 else { return nil }
        return AnyView(IfThenButton(call: c, st: c.lab(Branches.self), i: i))
    }
}

struct Branch: Identifiable { let id = UUID(); var condition = ""; var option: Int }

final class Branches: LabState {
    @Published var rows: [Int: [Branch]] = [:]
    @Published var fallback: [Int: Int] = [:]

    func begin(_ c: CallModel, _ i: Int) {
        guard rows[i] == nil else { return }
        let first = c.q[i].picked.filter { $0 < c.request.questions[i].options.count }.min() ?? 0
        rows[i] = [Branch(option: first == 0 ? 1 : 0)]
        fallback[i] = first
    }

    /// Nil until every condition is written.
    func text(_ q: Question, _ i: Int) -> String? {
        let r = (rows[i] ?? []).map { Branch(condition: $0.condition.trimmingCharacters(in: .whitespacesAndNewlines), option: $0.option) }
        guard !r.isEmpty, r.allSatisfy({ !$0.condition.isEmpty }) else { return nil }
        func name(_ o: Int) -> String { o < 0 ? "stop and ask me" : "option \(o + 1), \(cleanLabel(q.options[o].label).0)" }
        return "It depends:\n" + r.enumerated().map { "- \($0.offset == 0 ? "If" : "Else if") \($0.element.condition): \(name($0.element.option))." }.joined(separator: "\n")
            + "\n- Otherwise: \(name(fallback[i] ?? 0)).\nCheck which case holds, tell me what you found, then go on."
    }
}

struct IfThenButton: View {
    let call: CallModel
    @ObservedObject var st: Branches
    let i: Int
    @StateObject private var open = Flag()
    var body: some View {
        LabButton(title: "It depends…", icon: "arrow.triangle.branch", active: open.on) { st.begin(call, i); open.on = true }.help("Answer with a condition the agent can check")
            .popover(isPresented: Binding(get: { open.on }, set: { open.on = $0 }), arrowEdge: .bottom) {
                IfThenPanel(q: call.request.questions[i], st: st, i: i) { t in
                    call.lastChatQ = i
                    open.on = false
                    animate { _ = call.perform("set_other", ["q": i + 1, "text": t]) }
                }
            }
    }
}

struct IfThenPanel: View {
    let q: Question
    @ObservedObject var st: Branches
    let i: Int
    let use: (String) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array((st.rows[i] ?? []).enumerated()), id: \.element.id) { k, b in
                HStack(spacing: 8) {
                    Text(k == 0 ? "If" : "Else if").frame(width: 60, alignment: .leading).foregroundColor(T.muted)
                    TextField("the table has over a million rows", text: Binding(get: { b.condition }, set: { v in if st.rows[i]?.indices.contains(k) == true { st.rows[i]?[k].condition = v } })).textFieldStyle(.roundedBorder)
                    choice(Binding(get: { b.option }, set: { v in if st.rows[i]?.indices.contains(k) == true { st.rows[i]?[k].option = v } }))
                    Button { animate { st.rows[i]?.removeAll { $0.id == b.id } } } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain).pointer()
                        .opacity((st.rows[i]?.count ?? 0) > 1 ? 1 : 0).disabled((st.rows[i]?.count ?? 0) < 2).accessibilityLabel("Remove this condition")
                }
            }
            HStack(spacing: 8) {
                Text("Otherwise").foregroundColor(T.muted)
                Spacer()
                choice(Binding(get: { st.fallback[i] ?? 0 }, set: { st.fallback[i] = $0 }))
                Image(systemName: "minus.circle").opacity(0)
            }
            HStack {
                LabButton(title: "Another condition", icon: "plus") { animate { st.rows[i]?.append(Branch(option: 0)) } }.disabled((st.rows[i]?.count ?? 0) >= 4)
                Spacer()
                let t = st.text(q, i)
                PrimaryButton(title: "Use as my answer", enabled: t != nil) { if let t { use(t) } }
            }
        }.padding(16).frame(width: 600)
    }

    func choice(_ b: Binding<Int>) -> some View {
        Picker("", selection: b) {
            ForEach(q.options.indices, id: \.self) { o in Text("\(o + 1). \(cleanLabel(q.options[o].label).0)").tag(o) }
            Text("Stop and ask me").tag(-1)
        }.labelsHidden().frame(width: 190)
    }
}
