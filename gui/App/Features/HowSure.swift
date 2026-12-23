import SwiftUI

/// Tells the agent how firm each answer is, so it knows when to push back and when to just do it.
struct HowSure: LabFeature {
    let title = "How sure are you?"
    let blurb = "Mark an answer as firm, leaning or a guess. The agent gets one extra line: a guess invites it to push back, a firm answer tells it not to reopen the question."
    let group = LabGroup.decide

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .note(let c, let i) = slot else { return nil }
        return AnyView(SurePicker(call: c, st: c.lab(Sureness.self), i: i))
    }

    func amend(_ call: CallModel, _ r: Response) -> Response {
        guard r.kind == "answer" else { return r }
        var r = r
        for (i, level) in call.lab(Sureness.self).levels where call.answered(i) {
            r.addNote(level.line, to: call.request.questions[i].question)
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
    @Environment(\.iconsOnly) private var iconsOnly
    var body: some View {
        if call.answered(i) {
            let level = st.levels[i]
            Menu {
                ForEach(Sureness.Level.allCases, id: \.self) { l in
                    Toggle(l.rawValue, isOn: Binding(get: { level == l }, set: { on in animate { st.levels[i] = on ? l : nil } }))
                        .help("The agent will read: “\(l.line)”")
                }
                if level != nil { Button("Clear") { animate { st.levels[i] = nil } } }
            } label: {
                HStack(spacing: 5) {
                    if iconsOnly { Image(systemName: level?.icon ?? "questionmark.circle").font(.system(size: 13, weight: .medium)) }
                    else { Text(level?.rawValue ?? "How sure?"); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)) }
                }.font(.system(size: 12, weight: .medium)).foregroundColor(T.muted).lineLimit(1)
                    .padding(.horizontal, 6).frame(height: 26).contentShape(Rectangle()).hoverTint(6)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().pointer()
            .help(level.map { "How sure are you? \($0.rawValue). The agent will read: “\($0.line)”" } ?? "How sure are you? The agent is told how firm this answer is.")
            .accessibilityLabel("How sure are you?").accessibilityValue(level?.rawValue ?? "not set")
            .transition(.opacity)
        }
    }
}
