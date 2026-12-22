import SwiftUI

/// Two agents asking the same thing get the same answer without you typing it twice.
struct AnswerOnce: LabFeature {
    let title = "Answer once"
    let blurb = "Spots when another waiting session asks the same question. Your answer is filled in there too, ready to check and send. Also points out two sessions waiting on the same branch."
    let group = LabGroup.inbox

    static func same(_ a: Question, _ b: Question) -> Bool {
        let la = Set(a.options.map { cleanLabel($0.label).0.lowercased() }), lb = Set(b.options.map { cleanLabel($0.label).0.lowercased() })
        guard la == lb, a.multiSelect ?? false == b.multiSelect ?? false else { return false }
        let wa = Precedents.words(a.question), wb = Precedents.words(b.question)
        return a.question == b.question || Double(wa.intersection(wb).count) / Double(max(1, wa.union(wb).count)) >= 0.6
    }

    /// Questions in other waiting calls that ask the same thing.
    static func twins(_ store: Store, _ c: CallModel, _ i: Int) -> [(call: CallModel, i: Int)] {
        store.calls.filter { $0.id != c.id && $0.live }.flatMap { o in o.request.questions.indices.filter { same(o.request.questions[$0], c.request.questions[i]) }.map { (o, $0) } }
    }

    func sent(_ store: Store, _ call: CallModel, _ r: Response) {
        guard r.kind == "answer" else { return }
        for i in call.q.indices where call.answered(i) {
            for t in AnswerOnce.twins(store, call, i) where !t.call.answered(t.i) && t.call.q[t.i].note.isEmpty {
                AnswerOnce.copy(from: call, i, to: t.call, t.i)
            }
        }
    }

    static func copy(from c: CallModel, _ i: Int, to o: CallModel, _ k: Int) {
        let mine = c.request.questions[i].options, theirs = o.request.questions[k].options
        var picks = Set(c.q[i].picked.compactMap { p in p < mine.count ? theirs.firstIndex { cleanLabel($0.label).0.lowercased() == cleanLabel(mine[p].label).0.lowercased() } : nil })
        if c.q[i].picked.contains(c.otherIndex(i)) { picks.insert(o.otherIndex(k)); o.q[k].other = c.q[i].other }
        o.q[k].picked = picks
        o.q[k].note = c.q[i].note
        o.lab(FilledFrom.self).names[k] = c.sessionName
    }

    func view(_ slot: LabSlot) -> AnyView? {
        switch slot {
        case .question(let c, let i): return AnyView(FilledLine(call: c, st: c.lab(FilledFrom.self), i: i))
        case .inboxRow(let s, let c) where c.live:
            let twin = c.q.indices.lazy.compactMap { AnswerOnce.twins(s, c, $0).first }.first
            let near = s.calls.first { $0.id != c.id && $0.live && $0.request.cwd == c.request.cwd && $0.request.sessionId != c.request.sessionId && !c.request.branch.isEmpty && $0.request.branch == c.request.branch }
            let text = twin.map { "Same question as \($0.call.sessionName)" } ?? near.map { "Same branch as \($0.sessionName)" }
            return text.map { t in AnyView(Label(t, systemImage: "equal.square").font(.caption).foregroundColor(T.accent).lineLimit(1)) }
        default: return nil
        }
    }
}

final class FilledFrom: LabState { @Published var names: [Int: String] = [:] }

struct FilledLine: View {
    let call: CallModel
    @ObservedObject var st: FilledFrom
    let i: Int
    var body: some View {
        if let n = st.names[i] {
            HStack(spacing: 8) {
                Image(systemName: "equal.square").foregroundColor(T.accent)
                Text("Filled in with your answer to \(n). Nothing is sent yet.").fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                LinkButton(title: "Clear it") { animate { call.clear(i); call.q[i].note = ""; st.names[i] = nil } }
            }.font(.callout).padding(10).background(RoundedRectangle(cornerRadius: 8).fill(T.accent.opacity(0.08)))
        }
    }
}
