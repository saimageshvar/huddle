import SwiftUI

/// Three independent reviewers with different priorities vote on the options at the same time.
struct Council: LabFeature {
    let title = "Ask the council"
    let blurb = "Three reviewers who care about different things (keeping it simple, what could break, the person using it) vote separately. Their votes show on the options, with each one's reason."
    let group = LabGroup.decide
    let usesTokens = true

    func view(_ slot: LabSlot) -> AnyView? {
        switch slot {
        case .tools(let c, let i): return AnyView(CouncilButton(call: c, st: c.lab(CouncilVotes.self), i: i))
        case .option(let c, let i, let oi): return AnyView(CouncilMarks(st: c.lab(CouncilVotes.self), i: i, oi: oi))
        case .answers(let c, let i): return AnyView(CouncilCard(call: c, st: c.lab(CouncilVotes.self), i: i))
        default: return nil
        }
    }

    func chatContext(_ call: CallModel, _ i: Int) -> String { call.lab(CouncilVotes.self).takeForChat(call, i) }
}

struct Councillor { let name: String; let icon: String; let brief: String }

let councillors = [
    Councillor(name: "Simplicity", icon: "leaf", brief: "You maintain this code for years. You favour the least code, the fewest moving parts, and what is easy to undo."),
    Councillor(name: "Safety", icon: "shield", brief: "You get paged when it breaks. You look for data loss, silent failure, security holes and the case nobody mentioned."),
    Councillor(name: "People", icon: "person", brief: "You speak for whoever uses the result. You care about what they notice, how soon they get it, and whether it solves their actual problem."),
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
    let i: Int
    var body: some View {
        LabButton(title: st.votes[i]?.isEmpty == false ? "Vote again" : "Ask the council", icon: "person.3", active: st.asked.contains(i)) { animate { st.ask(call, i) } }
            .disabled(st.busy(i)).help("Three separate reviewers vote on the options")
    }
}

struct CouncilMarks: View {
    @ObservedObject var st: CouncilVotes
    let i: Int
    let oi: Int
    var body: some View {
        let who = councillors.indices.filter { st.votes[i]?[$0]?.picks.contains(oi) == true }
        if !who.isEmpty {
            HStack(spacing: 6) {
                ForEach(who, id: \.self) { k in
                    HStack(spacing: 3) { Image(systemName: councillors[k].icon); Text(councillors[k].name) }
                        .font(.caption.weight(.medium)).foregroundColor(T.accent).padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(T.accent.opacity(0.12)))
                }
            }.padding(.top, 3).transition(.opacity)
        }
    }
}

struct CouncilCard: View {
    let call: CallModel
    @ObservedObject var st: CouncilVotes
    let i: Int
    var body: some View {
        if st.asked.contains(i) {
            LabCardBox(icon: "person.3", title: st.busy(i) ? "The council is voting" : st.summary(call, i).isEmpty ? "The council could not vote" : st.summary(call, i),
                       onClose: st.busy(i) ? nil : { animate { st.asked.remove(i); st.votes[i] = nil } }) {
                ForEach(councillors.indices, id: \.self) { k in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: councillors[k].icon).foregroundColor(T.accent).frame(width: 18)
                        if let v = st.votes[i]?[k] {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(councillors[k].name + ": " + (v.picks.isEmpty ? "none of these" : v.picks.map { "\($0 + 1)" }.joined(separator: ", "))).fontWeight(.medium)
                                Text(v.reason).font(.callout).foregroundColor(T.muted)
                                if !v.worry.isEmpty { Text("Would change my mind: " + v.worry).font(.caption).foregroundColor(T.muted) }
                            }.fixedSize(horizontal: false, vertical: true)
                        } else if st.busy(i) { Text(councillors[k].name).fontWeight(.medium); ProgressView().controlSize(.mini) }
                        else { Text(councillors[k].name + " did not answer").foregroundColor(T.muted) }
                    }
                }
            }
        }
    }
}
