import SwiftUI

/// Hides the agent's own recommendation until you have picked, so the tag does not pick for you.
struct BlindPick: LabFeature {
    let title = "Blind pick"
    let blurb = "Hides the \"Recommended\" tag until you have chosen, then shows whether you and the agent agree. Keeps the tag from deciding for you."
    let group = LabGroup.decide

    func hidesRecommended(_ call: CallModel, _ i: Int) -> Bool { !call.answered(i) }

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .answers(let c, let i) = slot else { return nil }
        return AnyView(BlindReveal(call: c, i: i))
    }
}

struct BlindReveal: View {
    @ObservedObject var call: CallModel
    let i: Int
    var body: some View {
        let opts = call.request.questions[i].options
        let rec = opts.indices.filter { cleanLabel(opts[$0].label).1 }
        if !rec.isEmpty {
            let names = rec.map { "\($0 + 1). \(cleanLabel(opts[$0].label).0)" }.joined(separator: ", ")
            let agree = !call.q[i].picked.isDisjoint(with: rec)
            HStack(spacing: 6) {
                if call.answered(i) {
                    Image(systemName: agree ? "equal.circle.fill" : "arrow.triangle.branch").foregroundColor(agree ? T.done : T.note)
                    Text(agree ? "You and the agent agree." : "The agent recommended \(names).")
                } else {
                    Image(systemName: "eye.slash").foregroundColor(T.muted)
                    Text("The agent has a recommendation. It shows after you pick.").foregroundColor(T.muted)
                }
            }.font(.callout)
        }
    }
}
