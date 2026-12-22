import SwiftUI

/// The exact text the agent will receive, before it receives it.
struct AgentView: LabFeature {
    let title = "What the agent sees"
    let blurb = "An eye button beside Send shows your answers and notes word for word as the agent will read them, including lines other labs add and questions it will see as skipped."
    let group = LabGroup.send

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .footer(let c) = slot, c.live else { return nil }
        return AnyView(LabPopover(title: "What the agent sees", icon: "eye", help: "Your answers word for word") { AgentViewPanel(call: c).frame(width: 560, height: 420) })
    }

    static func text(_ c: CallModel) -> String {
        let r = c.outgoing(c.answerResponse())
        return c.request.questions.map { q in
            var s = q.question + "\n→ " + (r.answers?[q.question] ?? "")
            for (k, v) in (r.annotations?[q.question] ?? [:]).sorted(by: { $0.key < $1.key }) { s += "\n\(k): " + v }
            return s
        }.joined(separator: "\n\n")
    }
}

struct AgentViewPanel: View {
    @ObservedObject var call: CallModel
    var body: some View {
        let t = AgentView.text(call)
        VStack(alignment: .leading, spacing: 0) {
            ScrollView { Text(t).font(.system(.callout, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(16) }
            Divider()
            HStack {
                Text("\(t.count) characters" + (call.skippedCount > 0 ? " · \(call.skippedCount) skipped" : "")).font(.caption).foregroundColor(T.muted)
                Spacer()
                LabButton(title: "Copy", icon: "doc.on.doc") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(t, forType: .string) }
            }.padding(12)
        }
    }
}
