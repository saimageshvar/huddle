import SwiftUI

/// Rewrites a dense question in everyday words, in place, with the original one click away.
struct PlainWords: LabFeature {
    let title = "Plain words"
    let blurb = "One click rewrites the question and what each option means in short, everyday sentences. Option names stay as the agent wrote them, and your answer goes back unchanged."
    let group = LabGroup.understand
    let usesTokens = true

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .question(let c, let i) = slot else { return nil }
        return AnyView(PlainToggle(call: c, st: c.lab(Plain.self), i: i))
    }

    func reword(_ call: CallModel, _ i: Int) -> Question? {
        let st = call.lab(Plain.self)
        return st.on.contains(i) ? st.text[i] : nil
    }
}

final class Plain: LabState {
    @Published var on = Set<Int>()
    @Published var text: [Int: Question] = [:]
    @Published var busy = Set<Int>()
    @Published var error: [Int: String] = [:]

    func toggle(_ c: CallModel, _ i: Int) {
        defer { c.objectWillChange.send() }
        if on.remove(i) != nil { return }
        if text[i] != nil { on.insert(i); return }
        guard !busy.contains(i) else { return }
        busy.insert(i); error[i] = nil
        let q = c.request.questions[i]
        let prompt = """
        Rewrite this question for a busy person reading it cold. Use short sentences and everyday words, and explain any abbreviation or internal name in a few words. Keep every fact, number, file name and risk; add nothing and recommend nothing. Return one description per option, in the same order.

        Question: \(q.question)
        Options:
        \(q.options.enumerated().map { "\($0.offset + 1). \($0.element.label): \($0.element.description ?? "(no description)")" }.joined(separator: "\n"))
        """
        let schema: [String: Any] = ["type": "object", "required": ["question", "descriptions"], "properties": [
            "question": ["type": "string", "description": "First line is the question itself; more lines only if needed."],
            "descriptions": ["type": "array", "items": ["type": "string"]]]]
        c.labCheck("plain\(i)", prompt, schema: schema) { [weak self, weak c] d, err in
            guard let self, let c else { return }
            self.busy.remove(i)
            guard let t = d?["question"] as? String, !t.isEmpty, let ds = d?["descriptions"] as? [String], ds.count == q.options.count else {
                self.error[i] = err ?? "The rewrite did not match the options. Try again."
                return
            }
            var n = q
            n.question = t
            for k in ds.indices { n.options[k].description = ds[k] }
            self.text[i] = n
            self.on.insert(i)
            c.objectWillChange.send()
        }
    }
}

struct PlainToggle: View {
    let call: CallModel
    @ObservedObject var st: Plain
    let i: Int
    var body: some View {
        if st.busy.contains(i) {
            HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Rewriting in plain words…").type(.meta).foregroundColor(T.muted) }
        } else {
            LinkButton(title: st.on.contains(i) ? "Show the original" : "Plain words") { animate { st.toggle(call, i) } }.fixedSize()
        }
        if let e = st.error[i] { Text(e).type(.meta).foregroundColor(T.muted) }
    }
}
