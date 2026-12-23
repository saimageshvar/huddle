import SwiftUI

/// Looks for the answer the agent did not offer.
struct MissingOption: LabFeature {
    let title = "What's missing?"
    let blurb = "Looks through the code and the conversation for good answers the agent left off the list. One click turns a suggestion into your Something else answer."
    let group = LabGroup.decide
    let usesTokens = true

    func view(_ slot: LabSlot) -> AnyView? {
        switch slot {
        case .tools(let c, let i): return AnyView(MissingButton(call: c, st: c.lab(Missing.self), i: i))
        case .answers(let c, let i): return AnyView(MissingCard(call: c, st: c.lab(Missing.self), i: i))
        default: return nil
        }
    }
}

struct MissingIdea: Identifiable { let id = UUID(); let answer: String; let why: String; let cost: String }

final class Missing: LabState {
    @Published var ideas: [Int: [MissingIdea]] = [:]
    @Published var busy = Set<Int>()
    @Published var error: [Int: String] = [:]

    func find(_ c: CallModel, _ i: Int) {
        guard busy.insert(i).inserted else { return }
        ideas[i] = nil; error[i] = nil
        let prompt = """
        An AI coding agent asked the user Q\(i + 1) below and offered a fixed list of options. Look only at Q\(i + 1); the other questions are background. Find up to 3 answers to it that are missing from that list and could be better than what is there: a cheaper way, something the code base already does, a middle path, doing it later, or not doing it. Check the code and transcript before you propose one, and drop any idea the evidence does not support. Never repeat or reword a listed option. An empty list is a good answer when the list is complete.

        """ + c.checkContext(i)
        let schema: [String: Any] = ["type": "object", "required": ["ideas"], "properties": ["ideas": ["type": "array", "maxItems": 3, "items": [
            "type": "object", "required": ["answer", "why", "cost"], "properties": [
                "answer": ["type": "string", "description": "The answer in the user's voice, ready to send to the agent, one or two sentences."],
                "why": ["type": "string", "description": "One plain sentence: why it could beat the listed options, with the evidence."],
                "cost": ["type": "string", "description": "One short sentence: what it gives up."]]]]]]
        c.labCheck("missing\(i)", prompt, schema: schema, reads: true, model: "sonnet") { [weak self] d, err in
            guard let self else { return }
            self.busy.remove(i)
            guard let list = d?["ideas"] as? [[String: Any]] else { self.error[i] = err ?? "No answer came back."; return }
            self.ideas[i] = list.compactMap { x in
                guard let a = x["answer"] as? String, !a.isEmpty else { return nil }
                return MissingIdea(answer: a, why: x["why"] as? String ?? "", cost: x["cost"] as? String ?? "")
            }
        }
    }

    func use(_ c: CallModel, _ i: Int, _ idea: MissingIdea) {
        c.lastChatQ = i
        _ = c.perform("set_other", ["q": i + 1, "text": idea.answer])
    }
}

struct MissingButton: View {
    let call: CallModel
    @ObservedObject var st: Missing
    let i: Int
    var body: some View {
        LabButton(title: "What's missing?", icon: "plus.viewfinder", active: st.ideas[i] != nil) { animate { st.find(call, i) } }
            .disabled(st.busy.contains(i)).help("Look for good answers the agent left out")
    }
}

struct MissingCard: View {
    @ObservedObject var call: CallModel
    @ObservedObject var st: Missing
    let i: Int
    var body: some View {
        if st.busy.contains(i) { BusyLine(text: "Looking for options the agent left out…") }
        else if let e = st.error[i] { Text(e).font(.callout).foregroundColor(T.muted) }
        else if let ideas = st.ideas[i] {
            LabCardBox(icon: "plus.viewfinder", title: ideas.isEmpty ? "Nothing missing" : "Not on the list", onClose: { animate { st.ideas[i] = nil } }) {
                if ideas.isEmpty { Text("No better answer turned up in the code or the conversation.").font(.callout).foregroundColor(T.muted) }
                ForEach(ideas) { x in
                    HStack(alignment: .top, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(inlineMarkdown(x.answer)).fontWeight(.medium)
                            Text(inlineMarkdown(x.why)).font(.callout).foregroundColor(T.muted)
                            if !x.cost.isEmpty { Text(inlineMarkdown("Gives up: " + x.cost)).font(.caption).foregroundColor(T.muted) }
                        }.fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 4)
                        let used = call.q[i].picked.contains(call.otherIndex(i)) && call.q[i].other == x.answer
                        if used { Label("Using it", systemImage: "checkmark").font(.callout).foregroundColor(T.done).fixedSize() }
                        else if call.live { LabButton(title: "Use this", icon: "arrow.up.left") { animate { st.use(call, i, x) } } }
                    }.padding(.vertical, 3)
                }
            }
        }
    }
}
