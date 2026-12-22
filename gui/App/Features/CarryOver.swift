import SwiftUI

/// The side chat remembers what you discussed about the same session's earlier questions.
final class CarryOver: LabFeature {
    let title = "Pick up where we left off"
    let blurb = "When the same session asks again, the chat already knows what you talked about last time and what you answered, so you do not explain yourself twice. Forgotten when Huddle quits."
    let group = LabGroup.memory

    private var last: [String: (names: String, text: String)] = [:]

    func remember(_ c: CallModel, _ outcome: (Int) -> String) {
        let parts = c.q.indices.compactMap { i -> String? in
            let t = c.threads[i].filter { $0.action == nil && !$0.failed && !$0.text.isEmpty }.map { ($0.mine ? "User: " : "You: ") + splitPick($0.text, call: c).0 }.joined(separator: "\n")
            return t.isEmpty ? nil : "About \"\(c.request.questions[i].question.prefix(300))\":\n\(t.suffix(4000))\nOutcome: \(outcome(i))"
        }
        guard !parts.isEmpty else { return }
        let names = c.q.indices.filter { !c.threads[$0].isEmpty }.map { c.header($0) }.joined(separator: ", ")
        last[c.request.sessionId] = (names, String(parts.joined(separator: "\n\n").suffix(10_000)))
    }

    func sent(_ store: Store, _ call: CallModel, _ r: Response) {
        remember(call) { i in
            if r.kind == "dismiss" { return "the user dismissed the question" }
            if r.kind == "reframe", call.q[i].flagged { return "sent back: \(call.q[i].reason)" }
            return call.answered(i) ? "the user answered \(call.answerText(i))" + (call.q[i].note.isEmpty ? "" : ", with the note: \(call.q[i].note)") : "not answered"
        }
    }

    func left(_ store: Store, _ call: CallModel) { remember(call) { _ in "the agent closed the question before an answer" } }

    func arrived(_ store: Store, _ call: CallModel) {
        guard let l = last[call.request.sessionId] else { return }
        let st = call.lab(Carried.self)
        st.names = l.names; st.text = l.text
    }

    func chatContext(_ call: CallModel, _ i: Int) -> String {
        let st = call.lab(Carried.self)
        guard !st.text.isEmpty, !st.told else { return "" }
        st.told = true
        return "<huddle_last_chat>The same session asked the user something earlier, and you discussed it with them. Use it as background; the new question comes first.\n\(st.text)\n</huddle_last_chat>"
    }

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .chatTop(let c, _) = slot else { return nil }
        return AnyView(CarriedBar(st: c.lab(Carried.self)) { [weak self] in self?.last[c.request.sessionId] = nil })
    }
}

final class Carried: LabState { @Published var names = ""; var text = ""; var told = false }

struct CarriedBar: View {
    @ObservedObject var st: Carried
    let forget: () -> Void
    var body: some View {
        if !st.names.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "arrow.uturn.forward.circle").foregroundColor(T.accent)
                Text("Remembers your last chat: \(st.names)").lineLimit(1)
                Spacer(minLength: 6)
                if !st.told { LinkButton(title: "Forget") { animate { st.names = ""; st.text = "" }; forget() } }
            }.font(.caption).foregroundColor(T.muted).padding(.horizontal, 16).padding(.vertical, 7).background(T.page)
        }
    }
}
