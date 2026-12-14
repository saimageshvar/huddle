import SwiftUI

/// Bulk answers: one step for "the recommended answer everywhere except Q2", by chat or from Review.
extension CallModel {
    var recommendedFill: [(q: Int, o: Int)] {
        q.indices.compactMap { k in
            guard !answered(k), let o = request.questions[k].options.firstIndex(where: { cleanLabel($0.label).1 }) else { return nil }
            return (k, o)
        }
    }

    func fillRecommended() {
        for (k, o) in recommendedFill {
            _ = perform("select_options", ["q": k + 1, "letters": [String(UnicodeScalar(UInt8(97 + o)))]])
        }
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
            }.buttonStyle(.plain).pointer().help("Each pick shows in the chat with an Undo")
        }
    }
}
