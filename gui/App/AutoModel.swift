import SwiftUI

/// Auto model and cost: pick a model per question set by how hard it looks, unless you choose one in this chat, and count what the chat costs.
extension CallModel {
    var autoModel: String {
        let qs = request.questions
        let text = qs.map { q in q.question + q.options.map { ($0.label) + ($0.description ?? "") }.joined() }.joined().count
        let preview = qs.flatMap { $0.options }.map { $0.preview?.count ?? 0 }.reduce(0, +)
        let options = qs.map { $0.options.count }.reduce(0, +)
        if text > 1500 || preview > 2500 || qs.count >= 3 { return "opus" }
        if qs.count == 1 && options <= 3 && preview == 0 && text < 300 { return "haiku" }
        return "sonnet"
    }

    var effectiveModel: String { Labs.on(.autoModel) ? (modelOverride ?? autoModel) : Prefs.model }

    func noteCost(_ total: Double) {
        cost += max(0, total - agentCostBase)
        agentCostBase = total
    }
}

struct CostMeter: View {
    @ObservedObject var call: CallModel
    @ObservedObject var labs = Labs.shared
    var body: some View {
        if labs.enabled.contains(.autoModel) {
            Text(call.cost < 0.01 ? String(format: "$%.3f", call.cost) : String(format: "$%.2f", call.cost))
                .font(.system(size: 12).monospacedDigit()).foregroundColor(T.muted).fixedSize()
                .help("What the assistant and the background checks have cost for this question so far, at API prices")
        }
    }
}
