import SwiftUI
import CryptoKit

/// Keeps a half-written answer on disk and puts it back when the same session asks the same question again.
final class DraftRecovery: LabFeature {
    let title = "Draft recovery"
    let blurb = "Saves your picks, notes and chat as you go. If Huddle quits, the agent gives up, or the same question comes back, your work is there. Kept for a week in ~/.huddle/drafts."
    let group = LabGroup.memory

    static let dir = huddleHome + "/drafts"
    private var last: [UUID: Data] = [:]

    struct Saved: Codable {
        struct Q: Codable { var picked: [Int]; var other: String; var note: String; var chat: [Line] }
        struct Line: Codable { var mine: Bool; var text: String }
        var questions: [Q]
        var empty: Bool { questions.allSatisfy { $0.picked.isEmpty && $0.other.isEmpty && $0.note.isEmpty && $0.chat.isEmpty } }
    }

    static func path(_ r: Request) -> String {
        let s = r.sessionId + "\u{1}" + r.questions.map { $0.question + "\u{2}" + $0.options.map(\.label).joined(separator: "\u{2}") }.joined(separator: "\u{1}")
        return dir + "/" + SHA256.hash(data: Data(s.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined() + ".json"
    }

    func snapshot(_ c: CallModel) -> Saved {
        Saved(questions: c.q.indices.map { i in
            Saved.Q(picked: c.q[i].picked.sorted(), other: c.q[i].other, note: c.q[i].note,
                    chat: c.threads[i].filter { $0.action == nil && !$0.live && !$0.failed && !$0.text.isEmpty }.map { Saved.Line(mine: $0.mine, text: $0.text) })
        })
    }

    func save(_ c: CallModel) {
        let s = snapshot(c), p = DraftRecovery.path(c.request)
        guard let d = try? JSONEncoder().encode(s), d != last[c.id] else { return }
        if last[c.id] == nil && s.empty { return }
        last[c.id] = d
        try? FileManager.default.createDirectory(atPath: DraftRecovery.dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        FileManager.default.createFile(atPath: p, contents: d, attributes: [.posixPermissions: 0o600])
    }

    func arrived(_ store: Store, _ call: CallModel) {
        prune()
        guard let d = FileManager.default.contents(atPath: DraftRecovery.path(call.request)), let s = try? JSONDecoder().decode(Saved.self, from: d),
              s.questions.count == call.q.count, !s.empty else { return }
        for (i, q) in s.questions.enumerated() {
            call.q[i].picked = Set(q.picked.filter { $0 <= call.otherIndex(i) })
            call.q[i].other = q.other
            call.q[i].note = q.note
            call.threads[i] = q.chat.map { ChatMsg(mine: $0.mine, text: $0.text) }
        }
        let st = call.lab(Recovered.self)
        st.shown = true
        st.untold = Set(s.questions.indices.filter { !s.questions[$0].chat.isEmpty })
    }

    func tick(_ store: Store) { for c in store.calls where c.live { save(c) } }

    func sent(_ store: Store, _ call: CallModel, _ r: Response) {
        last[call.id] = nil
        try? FileManager.default.removeItem(atPath: DraftRecovery.path(call.request))
    }

    func left(_ store: Store, _ call: CallModel) { save(call); last[call.id] = nil }

    private func prune() {
        for n in (try? FileManager.default.contentsOfDirectory(atPath: DraftRecovery.dir)) ?? [] where n.hasSuffix(".json") {
            let p = DraftRecovery.dir + "/" + n
            if let d = (try? FileManager.default.attributesOfItem(atPath: p))?[.modificationDate] as? Date, Date().timeIntervalSince(d) > 7 * 86400 { try? FileManager.default.removeItem(atPath: p) }
        }
    }

    /// The new assistant has not seen the old chat, so the first message about a question carries it.
    func chatContext(_ call: CallModel, _ i: Int) -> String {
        let st = call.lab(Recovered.self)
        guard st.untold.remove(i) != nil else { return "" }
        let t = call.threads[i].dropLast(2).filter { $0.action == nil && !$0.text.isEmpty }.map { ($0.mine ? "User: " : "You: ") + $0.text }.joined(separator: "\n\n")
        return t.isEmpty ? "" : "<huddle_earlier_chat>This chat about Q\(i + 1) began before a restart. What was said:\n\(t.suffix(8000))\n</huddle_earlier_chat>"
    }

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .question(let c, _) = slot else { return nil }
        return AnyView(RecoveredBar(call: c, st: c.lab(Recovered.self)))
    }
}

final class Recovered: LabState {
    @Published var shown = false
    var untold = Set<Int>()
}

struct RecoveredBar: View {
    let call: CallModel
    @ObservedObject var st: Recovered
    var body: some View {
        if st.shown {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath").foregroundColor(T.accent)
                Text("Your earlier answer to this is back.")
                Spacer(minLength: 6)
                LinkButton(title: "Start fresh") {
                    animate { for i in call.q.indices { call.q[i] = QState(); call.threads[i] = [] }; st.untold = []; st.shown = false }
                }
                LinkButton(title: "Keep it") { animate { st.shown = false } }
            }.font(.callout).padding(10).background(RoundedRectangle(cornerRadius: 8).fill(T.accent.opacity(0.08)))
        }
    }
}
