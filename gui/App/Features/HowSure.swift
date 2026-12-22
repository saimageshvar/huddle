import SwiftUI

/// Tells the agent how firm each answer is, so it knows when to push back and when to just do it.
struct HowSure: LabFeature {
    let title = "How sure are you?"
    let blurb = "Mark an answer as firm, leaning or a guess. The agent gets one extra line: a guess invites it to push back, a firm answer tells it not to reopen the question."
    let group = LabGroup.decide

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .answers(let c, let i) = slot else { return nil }
        return AnyView(SurePicker(call: c, st: c.lab(Sureness.self), i: i))
    }

    func amend(_ call: CallModel, _ r: Response) -> Response {
        guard r.kind == "answer" else { return r }
        var r = r
        for (i, level) in call.lab(Sureness.self).levels where call.answered(i) {
            let q = call.request.questions[i].question
            var a = r.annotations?[q] ?? [:]
            a["notes"] = [a["notes"], level.line].compactMap { $0 }.joined(separator: "\n")
            r.annotations = (r.annotations ?? [:]).merging([q: a]) { $1 }
        }
        return r
    }

    func chatContext(_ call: CallModel, _ i: Int) -> String {
        guard let l = call.lab(Sureness.self).levels[i], call.answered(i) else { return "" }
        return "<huddle_sureness>The user marked their current answer to Q\(i + 1) as: \(l.rawValue).</huddle_sureness>"
    }
}

final class Sureness: LabState {
    enum Level: String, CaseIterable {
        case firm = "Firm", leaning = "Leaning", guess = "A guess"
        var line: String {
            switch self {
            case .firm: return "How sure I am: firm. Go ahead without reopening this."
            case .leaning: return "How sure I am: leaning this way. If you know a strong reason against it, tell me before you start."
            case .guess: return "How sure I am: this is a guess. Check it first, and push back if another option is better."
            }
        }
        var icon: String { self == .firm ? "lock" : self == .leaning ? "arrow.up.forward" : "questionmark" }
    }
    @Published var levels: [Int: Level] = [:]
}

struct SurePicker: View {
    @ObservedObject var call: CallModel
    @ObservedObject var st: Sureness
    let i: Int
    var body: some View {
        if call.answered(i) {
            FlowRow(spacing: 6) {
                Text("How sure are you?").font(.callout).foregroundColor(T.muted).padding(.vertical, 5)
                ForEach(Sureness.Level.allCases, id: \.self) { l in
                    LabButton(title: l.rawValue, icon: l.icon, active: st.levels[i] == l) { animate { st.levels[i] = st.levels[i] == l ? nil : l } }
                        .help("The agent will read: “\(l.line)”")
                }
            }.transition(.opacity)
        }
    }
}
