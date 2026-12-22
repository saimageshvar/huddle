import SwiftUI

/// Guesses your answer from how you decided before, keeps the guess sealed until you pick, and keeps score.
struct SecondSelf: LabFeature {
    let title = "Second self"
    let blurb = "Learns from your past answers and guesses what you will pick. The guess stays sealed until you choose, and it keeps score. Once it is right most of the time, it shows its guess up front."
    let group = LabGroup.memory
    let usesTokens = true
    let usesDecisions = true

    static let needed = 5

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .answers(let c, let i) = slot else { return nil }
        return AnyView(GuessLine(call: c, st: c.lab(Guesses.self), i: i).onAppear { c.lab(Guesses.self).make(c) })
    }

    func sent(_ store: Store, _ call: CallModel, _ r: Response) {
        guard r.kind == "answer" else { return }
        let st = call.lab(Guesses.self)
        GuessScore.shared.add(st.picks.filter { call.answered($0.key) }.map { !call.q[$0.key].picked.isDisjoint(with: $0.value.picks) })
    }
}

struct Guess { var picks: [Int]; var why: String }

final class GuessScore: ObservableObject {
    static let shared = GuessScore()
    static let path = huddleHome + "/guesses.json"
    /// The latest 50 results, oldest first.
    @Published private(set) var results: [Bool]
    init() { results = (try? JSONDecoder().decode([Bool].self, from: Data(contentsOf: URL(fileURLWithPath: Self.path)))) ?? [] }
    func add(_ r: [Bool]) {
        guard !r.isEmpty else { return }
        results = Array((results + r).suffix(50))
        try? JSONEncoder().encode(results).write(to: URL(fileURLWithPath: Self.path))
    }
    var right: Int { results.filter { $0 }.count }
    var trusted: Bool { results.count >= 10 && Double(right) / Double(results.count) >= 0.8 }
}

final class Guesses: LabState {
    @Published var picks: [Int: Guess] = [:]
    private var asked = false

    func make(_ c: CallModel) {
        let past = Decisions.shared.all.filter { $0.kind == "answer" }
        guard !asked, c.live, past.count >= SecondSelf.needed else { return }
        asked = true
        let rules = Rules.shared.list
        let prompt = """
        Guess how this user will answer the questions at the end, from how they decided before. Look for what they tend to value; the agent's recommended option is only a hint. Give the option numbers and, in one short sentence addressed to the user, the habit you based it on. If there is nothing to go on for a question, leave it out.

        \(rules.isEmpty ? "" : "Their standing rules:\n" + rules.map { "- " + $0 }.joined(separator: "\n") + "\n\n")Past decisions, oldest first:
        \(past.suffix(40).map { d in "- \(d.question.prefix(300)) [options: \(d.options.joined(separator: " | ").prefix(300))] → \(d.answer.prefix(200))" + (d.note.isEmpty ? "" : " (note: \(d.note.prefix(200)))") }.joined(separator: "\n"))

        New questions:
        \(questionsBlock(c.request))
        """
        let schema: [String: Any] = ["type": "object", "required": ["guesses"], "properties": ["guesses": ["type": "array", "items": [
            "type": "object", "required": ["q", "picks", "why"], "properties": [
                "q": ["type": "integer"], "picks": ["type": "array", "items": ["type": "integer"], "description": "Option numbers from 1."], "why": ["type": "string"]]]]]]
        c.labCheck("guess", prompt, schema: schema) { [weak self, weak c] d, _ in
            guard let self, let c else { return }
            for g in d?["guesses"] as? [[String: Any]] ?? [] {
                guard let q = g["q"] as? Int, c.q.indices.contains(q - 1), !c.answered(q - 1) else { continue }
                let p = (g["picks"] as? [Int] ?? []).map { $0 - 1 }.filter { c.request.questions[q - 1].options.indices.contains($0) }
                if !p.isEmpty { self.picks[q - 1] = Guess(picks: p, why: g["why"] as? String ?? "") }
            }
        }
    }
}

struct GuessLine: View {
    @ObservedObject var call: CallModel
    @ObservedObject var st: Guesses
    @ObservedObject var score = GuessScore.shared
    @ObservedObject var log = Decisions.shared
    let i: Int
    var body: some View {
        let n = log.all.filter { $0.kind == "answer" }.count
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "person.crop.circle.dashed").foregroundColor(T.accent)
            if let g = st.picks[i] {
                let names = g.picks.map { "\($0 + 1). \(cleanLabel(call.request.questions[i].options[$0].label).0)" }.joined(separator: ", ")
                let tally = score.results.isEmpty ? "" : " Right \(score.right) of \(score.results.count) so far."
                if call.answered(i) {
                    Text((call.q[i].picked.isDisjoint(with: g.picks) ? "I had guessed \(names). " : "Just what I guessed. ") + g.why + tally)
                } else if score.trusted {
                    Text("You will probably pick \(names). \(g.why)")
                    if call.live { LinkButton(title: "Yes") { animate { for p in g.picks where !call.q[i].picked.contains(p) { call.select(i, p) } } } }
                } else { Text("I have a guess about your answer. Pick to see it." + tally) }
            } else if n < SecondSelf.needed { Text("Learning how you decide: \(n) of \(SecondSelf.needed) answers seen.") }
            else if call.oneShots["guess"] != nil { Text("Guessing your answer…") }
            else { Text("Nothing in your past answers says how you will answer this.") }
        }.font(.callout).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
    }
}
