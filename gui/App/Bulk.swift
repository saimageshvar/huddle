import SwiftUI

/// Bulk answers: one step for "the recommended answer everywhere except Q2", by chat or from Review.
extension CallModel {
    var recommendedFill: [(q: Int, o: [Int])] {
        q.indices.compactMap { k in
            let opts = request.questions[k].options
            let o = opts.indices.filter { cleanLabel(opts[$0].label).1 }
            guard !answered(k), let first = o.first else { return nil }
            return (k, request.questions[k].multiSelect == true ? o : [first])
        }
    }

    func fillRecommended() {
        let back = lastChatQ
        for (k, o) in recommendedFill {
            lastChatQ = k
            _ = perform("select_options", ["q": k + 1, "options": o.map { "\($0 + 1)" }])
        }
        lastChatQ = back
    }
}

struct BulkFillButton: View {
    @ObservedObject var call: CallModel
    @ObservedObject var labs = Labs.shared
    var body: some View {
        let n = call.recommendedFill.count
        if labs.enabled.contains(.bulkAnswers) && call.live && n > 0 {
            Button { animate { call.fillRecommended() } } label: {
                HStack(spacing: 6) { Image(systemName: "checklist"); Text("Take the recommended answer for \(n) unanswered") }
                    .font(.callout).padding(.horizontal, 10).padding(.vertical, 6)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(T.border)).hoverTint(8)
            }.buttonStyle(.plain).pointer().help("Each pick shows in its question's chat with an Undo")
        }
    }
}
