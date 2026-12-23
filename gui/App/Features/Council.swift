import SwiftUI

/// Three independent reviewers with different priorities vote on the options at the same time.
struct Council: LabFeature {
    let title = "Ask the council"
    let blurb = "Three reviewers vote separately: a maintainer who lives with the code, a skeptic who looks for how each option fails, and a goal keeper who holds it to what you asked for. Their votes show on the options, and each one's reason opens beside them."
    let group = LabGroup.decide
    let usesTokens = true

    func view(_ slot: LabSlot) -> AnyView? {
        switch slot {
        case .tools(let c, let i): return AnyView(CouncilButton(call: c, st: c.lab(CouncilVotes.self), peek: c.peek, i: i))
        case .option(let c, let i, let oi): return AnyView(CouncilMarks(st: c.lab(CouncilVotes.self), i: i, oi: oi))
        case .peek(let c, let i): return AnyView(CouncilPeek(call: c, st: c.lab(CouncilVotes.self), i: i))
        default: return nil
        }
    }

    func chatContext(_ call: CallModel, _ i: Int) -> String { call.lab(CouncilVotes.self).takeForChat(call, i) }
}

struct Councillor { let name: String; let icon: String; let role: String; let brief: String }

let councillors = [
    Councillor(name: "Maintainer", icon: "wrench.and.screwdriver", role: "lives with this code for years",
               brief: "You own this codebase and will still be changing it in two years. First look at how the code already solves similar problems. Vote for what fits those patterns with the fewest new parts and is cheapest to change later."),
    Councillor(name: "Skeptic", icon: "exclamationmark.shield", role: "looks for how each option fails",
               brief: "You assume every option is wrong until shown otherwise, the recommended one included. First work out how each one fails: lost data, silent errors, security holes, load, or a claim in the question that the code does not support. Vote for the option whose worst case is easiest to live with."),
    Councillor(name: "Goal keeper", icon: "target", role: "holds it to what you asked for",
               brief: "You speak for what the user set out to do and the people who will use the result. First search the transcript for what the user asked for and the limits they set. Vote for the option that gets them that result soonest, and call out work nobody asked for."),
]

struct CouncilVote { var picks: [Int]; var reason: String; var worry: String }

final class CouncilVotes: LabState {
    /// Votes by question, then councillor; a missing councillor is still thinking.
    @Published var votes: [Int: [Int: CouncilVote]] = [:]
    @Published var asked = Set<Int>()
    @Published var failed: [Int: Int] = [:]
    private var told = Set<Int>()

    func busy(_ i: Int) -> Bool { asked.contains(i) && (votes[i]?.count ?? 0) + (failed[i] ?? 0) < councillors.count }

    func ask(_ c: CallModel, _ i: Int) {
        guard !busy(i) else { return }
        asked.insert(i); votes[i] = [:]; failed[i] = 0; told.remove(i)
        let n = c.request.questions[i].options.count
        let schema: [String: Any] = ["type": "object", "required": ["picks", "reason", "worry"], "properties": [
            "picks": ["type": "array", "items": ["type": "integer"], "description": "Option numbers from 1. Empty when no option is acceptable to you."],
            "reason": ["type": "string", "description": "One plain sentence with the fact that decided it."],
            "worry": ["type": "string", "description": "One short sentence: what would change your mind, or empty."]]]
        for (k, who) in councillors.enumerated() {
            let prompt = """
            You are one of three reviewers voting separately on Q\(i + 1), a question an AI coding agent asked the user. \(who.brief) Judge only from that point of view; the other two cover the rest. The "(Recommended)" tag and the user's current answer are not evidence. Look at the code or transcript when a claim matters to your vote. \(c.request.questions[i].multiSelect == true ? "Pick every option you support." : "Pick one option.")

            """ + c.checkContext(i)
            c.labCheck("council\(i).\(k)", prompt, schema: schema, reads: true) { [weak self] d, _ in
                guard let self else { return }
                guard let d, let reason = d["reason"] as? String else { self.failed[i, default: 0] += 1; return }
                let picks = (d["picks"] as? [Int] ?? []).map { $0 - 1 }.filter { (0..<n).contains($0) }
                self.votes[i, default: [:]][k] = CouncilVote(picks: picks, reason: reason, worry: d["worry"] as? String ?? "")
            }
        }
    }

    func summary(_ c: CallModel, _ i: Int) -> String {
        guard let v = votes[i], !v.isEmpty else { return "" }
        let n = c.request.questions[i].options.count
        let tally = (0..<n).map { o in v.values.filter { $0.picks.contains(o) }.count }
        let top = tally.max() ?? 0
        if top == 0 { return "None of them likes an option" }
        let lead = (0..<n).filter { tally[$0] == top }.map { "\($0 + 1)" }
        if lead.count > 1 { return top == 1 ? "They disagree" : "Tied between \(lead.joined(separator: " and "))" }
        return top == councillors.count ? "All three pick \(lead[0])" : "\(top) of \(v.count) pick \(lead[0])"
    }

    func takeForChat(_ c: CallModel, _ i: Int) -> String {
        guard !busy(i), let v = votes[i], !v.isEmpty, told.insert(i).inserted else { return "" }
        return "<huddle_council>Three separate reviewers voted; the user sees this beside the options:\n" + v.sorted { $0.key < $1.key }.map {
            "- \(councillors[$0.key].name): " + ($0.value.picks.isEmpty ? "none" : "option " + $0.value.picks.map { "\($0 + 1)" }.joined(separator: ", ")) + ". \($0.value.reason)"
        }.joined(separator: "\n") + "\n</huddle_council>"
    }
}

struct CouncilButton: View {
    let call: CallModel
    @ObservedObject var st: CouncilVotes
    @ObservedObject var peek: PeekState
    let i: Int
    var body: some View {
        LabButton(title: "Ask the council", icon: "person.2", active: peek.side[i] == "Council") { press() }
            .help("A maintainer, a skeptic and a goal keeper vote separately on the options")
    }

    func press() {
        call.openPeek(i, "Council")
        if !st.asked.contains(i) { animate { st.ask(call, i) } }
    }
}

struct CouncilMarks: View {
    @ObservedObject var st: CouncilVotes
    let i: Int
    let oi: Int
    var body: some View {
        let who = councillors.indices.filter { st.votes[i]?[$0]?.picks.contains(oi) == true }
        if !who.isEmpty {
            HStack(spacing: 4) {
                ForEach(who, id: \.self) { k in
                    Image(systemName: councillors[k].icon).font(.system(size: 10, weight: .semibold)).foregroundColor(Tint.gray.fg)
                        .frame(width: 20, height: 20).background(Circle().fill(Tint.gray.bg))
                        .help("\(councillors[k].name) picks this: \(st.votes[i]?[k]?.reason ?? "")")
                        .accessibilityElement().accessibilityLabel("\(councillors[k].name) picks this")
                }
            }.transition(.opacity)
        }
    }
}

struct CouncilPeek: View {
    let call: CallModel
    @ObservedObject var st: CouncilVotes
    let i: Int
    var body: some View {
        let busy = st.busy(i), summary = st.summary(call, i)
        VStack(alignment: .leading, spacing: 17) {
            PeekTitle(busy ? "The council is voting" : summary.isEmpty ? "The council could not vote" : summary)
            ForEach(councillors.indices, id: \.self) { k in reviewer(k, busy) }
            if !busy, call.live { LinkButton(title: "Vote again") { animate { st.ask(call, i) } } }
            Labs.shared.active.first { $0.id == "MissingOption" }?.view(.peek(call, i)).environment(\.belowAnother, true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    func reviewer(_ k: Int, _ busy: Bool) -> some View {
        let who = councillors[k], role = who.role.prefix(1).uppercased() + who.role.dropFirst()
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: who.icon).font(.system(size: 10, weight: .semibold)).foregroundColor(Tint.gray.fg)
                .frame(width: 20, height: 20).background(Circle().fill(Tint.gray.bg)).help(role).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                if let v = st.votes[i]?[k] {
                    (Text(who.name).fontWeight(.semibold) + Text(" picks " + (v.picks.isEmpty ? "none of these" : v.picks.map { "\($0 + 1)" }.joined(separator: ", ")))).type(.small)
                        .help(([role] + v.picks.map { "\($0 + 1). \(cleanLabel(call.request.questions[i].options[$0].label).0)" }).joined(separator: "\n"))
                    Text(inlineMarkdown(v.reason)).type(.small)
                    if !v.worry.isEmpty { Text(inlineMarkdown("Would change my mind: " + v.worry)).type(.meta).foregroundColor(T.muted) }
                } else if busy {
                    HStack(spacing: 8) { Text(who.name).type(.small).fontWeight(.semibold); ProgressView().controlSize(.mini).accessibilityLabel("Thinking") }
                    Text(role).type(.meta).foregroundColor(T.muted)
                } else { Text(who.name + " did not answer").type(.small).foregroundColor(T.muted) }
            }.foregroundColor(T.ink).fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }
}
