import SwiftUI

/// Finds habits in the decision log and offers them as standing rules.
struct LearnRules: LabFeature {
    let title = "Learn my rules"
    let blurb = "Reads your past answers and suggests the rules you seem to follow, each with the answers behind it. Keep one and it joins My rules in Settings (used while \"Remember my rules\" is on)."
    let group = LabGroup.memory
    let usesTokens = true
    let usesDecisions = true

    static let needed = 6

    func view(_ slot: LabSlot) -> AnyView? {
        switch slot {
        case .inbox: return AnyView(LearnButton(st: Habits.shared))
        default: return nil
        }
    }
}

struct Habit: Identifiable { let id = UUID(); let rule: String; let evidence: [String] }

final class Habits: ObservableObject {
    static let shared = Habits()
    @Published var found: [Habit]?
    @Published var busy = false
    @Published var error: String?
    private var shot: OneShot?

    func look() {
        guard !busy else { return }
        let past = Array(Decisions.shared.all.filter { $0.kind != "dismiss" }.suffix(80))
        busy = true; error = nil; found = nil
        let have = Rules.shared.list
        let prompt = """
        Below are one person's answers to an AI coding agent's questions. Find up to 5 standing rules they follow: preferences that show in at least two separate answers and would help an agent answer for them next time. Write each as a short instruction in their voice. Skip anything specific to one task, anything only the agent's recommendation explains, and anything already in their rules. An empty list is fine.

        Their rules now:
        \(have.isEmpty ? "(none)" : have.map { "- " + $0 }.joined(separator: "\n"))

        Answers:
        \(past.enumerated().map { "\($0.offset + 1). [\($0.element.repo)] \($0.element.question.prefix(300)) (options: \($0.element.options.joined(separator: " | ").prefix(300))) → \($0.element.kind == "reframe" ? "sent back: " : "")\($0.element.answer.prefix(300))" + ($0.element.note.isEmpty ? "" : " | note: \($0.element.note.prefix(300))") }.joined(separator: "\n"))
        """
        let schema: [String: Any] = ["type": "object", "required": ["rules"], "properties": ["rules": ["type": "array", "maxItems": 5, "items": [
            "type": "object", "required": ["rule", "answers"], "properties": ["rule": ["type": "string"], "answers": ["type": "array", "items": ["type": "integer"], "description": "Numbers of the answers that show it."]]]]]]
        shot = OneShot.run(prompt, schema: schema, cwd: NSHomeDirectory(), model: "sonnet") { [weak self] out in
            guard let self else { return }
            self.busy = false
            guard let list = out.data?["rules"] as? [[String: Any]] else { self.error = out.error ?? "No answer came back."; return }
            self.found = list.compactMap { r in
                let from = Array(Set(r["answers"] as? [Int] ?? [])).sorted().filter { past.indices.contains($0 - 1) }
                guard let t = r["rule"] as? String, !t.isEmpty, from.count >= 2, !Rules.shared.list.contains(t) else { return nil }
                return Habit(rule: t, evidence: from.map { "\(past[$0 - 1].header): \(past[$0 - 1].answer)" })
            }
        }
        if shot == nil { busy = false; error = "Could not start. Is the claude command installed?" }
    }

    func keep(_ h: Habit) { Rules.shared.add(h.rule.replacingOccurrences(of: "\n", with: " ")); found?.removeAll { $0.id == h.id } }
}

struct LearnButton: View {
    @ObservedObject var st: Habits
    @ObservedObject var log = Decisions.shared
    var body: some View {
        let n = log.all.filter { $0.kind != "dismiss" }.count
        LabPopover(title: "Find my rules", icon: "sparkle.magnifyingglass", help: n < LearnRules.needed ? "Needs \(LearnRules.needed) answers to look at; \(n) so far" : "Look for habits in your past answers",
                   onOpen: { if n >= LearnRules.needed, st.found == nil { st.look() } }) { HabitsPanel(st: st, seen: n).frame(width: 460) }
            .padding(.horizontal, 12).padding(.bottom, 8).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HabitsPanel: View {
    @ObservedObject var st: Habits
    let seen: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if seen < LearnRules.needed { Text("Answer a few more questions first: \(seen) of \(LearnRules.needed) so far.").foregroundColor(T.muted) }
            else if st.busy { BusyLine(text: "Reading \(min(seen, 80)) answers…") }
            else if let e = st.error { Text(e).foregroundColor(T.muted) }
            else if let f = st.found {
                if f.isEmpty { Text("No other habit shows in two or more answers.").foregroundColor(T.muted) }
                ForEach(f) { h in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(h.rule).fontWeight(.medium)
                        Text("Seen in: " + h.evidence.prefix(3).joined(separator: "; ")).font(.caption).foregroundColor(T.muted)
                        HStack { LabButton(title: "Keep as a rule", icon: "checkmark") { animate { st.keep(h) } }; LabButton(title: "No", icon: "xmark") { animate { st.found?.removeAll { $0.id == h.id } } } }
                    }.fixedSize(horizontal: false, vertical: true)
                }
                LinkButton(title: "Look again") { st.look() }
            }
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
    }
}
