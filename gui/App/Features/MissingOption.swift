import SwiftUI

/// Looks for the answer the agent did not offer.
struct MissingOption: LabFeature {
    let title = "What's missing?"
    let blurb = "Looks through the code and the conversation for good answers the agent left off the list. One click turns a suggestion into your Something else answer."
    let group = LabGroup.decide
    let usesTokens = true
    let rank = 2

    func view(_ slot: LabSlot) -> AnyView? {
        switch slot {
        case .tools(let c, let i): return AnyView(MissingButton(call: c, st: c.lab(Missing.self), peek: c.peek, i: i))
        case .peek(let c, let i): return AnyView(MissingPeek(call: c, st: c.lab(Missing.self), i: i))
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
    @ObservedObject var peek: PeekState
    let i: Int
    var body: some View {
        LabButton(title: "What's missing?", icon: "plus", active: peek.side[i] == "MissingOption") { press() }
            .help("Look for good answers the agent left out")
    }

    func press() {
        call.openPeek(i, "MissingOption")
        if st.ideas[i] == nil, st.error[i] == nil { animate { st.find(call, i) } }
    }
}

struct MissingPeek: View {
    @ObservedObject var call: CallModel
    @ObservedObject var st: Missing
    @Environment(\.belowAnother) private var below
    let i: Int

    init(call: CallModel, st: Missing, i: Int) { self.call = call; self.st = st; self.i = i }

    var body: some View {
        let ideas = st.ideas[i] ?? []
        if !ideas.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                if below { Hairline(); Text("Not on the list").type(.option).accessibilityAddTraits(.isHeader) } else { PeekTitle("Not on the list") }
                ForEach(ideas) { idea($0) }
            }.foregroundColor(T.ink).frame(maxWidth: .infinity, alignment: .leading)
        } else if !below {
            VStack(alignment: .leading, spacing: 12) {
                PeekTitle(st.ideas[i] == nil ? "What's missing?" : "Nothing missing")
                if st.busy.contains(i) { BusyLine(text: "Looking for options the agent left out…") }
                else {
                    PeekRetry(text: st.error[i] ?? "No better answer turned up in the code or the conversation.", title: st.error[i] == nil ? "Look again" : "Try again", live: call.live) {
                        animate { st.find(call, i) }
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    func idea(_ x: MissingIdea) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(inlineMarkdown(x.answer)).type(.option)
                Text(inlineMarkdown(x.why)).type(.meta).foregroundColor(T.muted)
                if !x.cost.isEmpty { Text(inlineMarkdown("Gives up: " + x.cost)).type(.meta).foregroundColor(T.muted) }
            }.fixedSize(horizontal: false, vertical: true)
            if call.q[i].picked.contains(call.otherIndex(i)) && call.q[i].other == x.answer {
                HStack(spacing: 6) { Image(systemName: "checkmark"); Text("Using it") }
                    .font(.system(size: 13, weight: .medium)).foregroundColor(T.done).frame(height: 32).accessibilityElement(children: .combine)
            } else if call.live { OutlineButton(title: "Use this", icon: "arrow.turn.down.left") { animate { st.use(call, i, x) } } }
        }
    }
}
