import SwiftUI

/// Remember my rules: standing preferences kept in ~/.huddle/rules.md, one per line, sent to the assistant with the Labs block.
final class Rules: ObservableObject {
    static let shared = Rules()
    static let path = huddleHome + "/rules.md"
    @Published var text: String { didSet { save() } }

    private init() { text = (try? String(contentsOfFile: Rules.path, encoding: .utf8)) ?? "" }

    var list: [String] {
        text.split(separator: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-* ").union(.whitespaces)) }.filter { !$0.isEmpty }
    }

    func add(_ rule: String) {
        let r = rule.split(whereSeparator: { $0.isNewline }).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !r.isEmpty, !list.contains(r) else { return }
        text = (text.isEmpty || text.hasSuffix("\n") ? text : text + "\n") + "- " + r + "\n"
    }

    private func save() { try? text.write(toFile: Rules.path, atomically: true, encoding: .utf8) }
}

struct RulesSettings: View {
    @ObservedObject var rules = Rules.shared
    @ObservedObject var labs = Labs.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("My rules").font(.title2.weight(.semibold))
            Text("Standing preferences the assistant applies to every question, one per line. The assistant can suggest new ones; each needs your OK. Used while \"Remember my rules\" is on in Labs" + (labs.enabled.contains(.prefMemory) ? "." : " (it is off now)."))
                .foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
            TextEditor(text: $rules.text).font(.body).frame(minHeight: 280)
                .padding(6).overlay(RoundedRectangle(cornerRadius: 8).stroke(T.border))
        }
    }
}

extension CallModel {
    func proposeRule(_ a: [String: Any]) -> (ok: Bool, text: String) {
        guard Labs.on(.prefMemory) else { return (false, "Rejected: remembering rules is turned off.") }
        let r = (a["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !r.isEmpty else { return (false, "Rejected: the rule text is empty.") }
        var n = ActionNote(summary: "Remember this rule for every question: “\(r)”?")
        n.confirm = .rule(r)
        insertConfirm(n)
        return (true, "Waiting for the user to click Remember on the card in the chat. Nothing is saved yet.")
    }
}
