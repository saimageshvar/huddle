import SwiftUI

struct AnswerWarning: Identifiable {
    let id = UUID()
    let q: Int
    let text: String
    var fixLabel: String?
    var fixTool: String?
    var fixArgs: [String: Any] = [:]
}

let warningSchema: [String: Any] = [
    "type": "object", "required": ["warnings"],
    "properties": ["warnings": ["type": "array", "items": [
        "type": "object", "required": ["q", "text", "fix_tool"],
        "properties": [
            "q": ["type": "integer", "description": "Question number the warning is about, from 1."],
            "text": ["type": "string", "description": "One or two plain sentences: what looks wrong and the evidence."],
            "fix_label": ["type": "string", "description": "Short button text for the fix, like \"Pick b instead\"."],
            "fix_tool": ["type": "string", "enum": ["none", "select_options", "set_other", "set_note"]],
            "fix_args": ["type": "string", "description": "JSON object of arguments for fix_tool, for example {\"letters\":[\"b\"]} or {\"text\":\"...\",\"mode\":\"replace\"}."],
        ]]]],
]

func parseWarnings(_ data: [String: Any]?, count: Int) -> [AnswerWarning] {
    ((data?["warnings"] as? [[String: Any]]) ?? []).compactMap { w in
        guard let n = w["q"] as? Int, (1...count).contains(n), let t = w["text"] as? String, !t.isEmpty else { return nil }
        var a = AnswerWarning(q: n - 1, text: t)
        if let tool = w["fix_tool"] as? String, tool != "none",
           let args = (w["fix_args"] as? String).flatMap({ try? JSONSerialization.jsonObject(with: Data($0.utf8)) }) as? [String: Any] {
            a.fixTool = tool; a.fixArgs = args; a.fixLabel = (w["fix_label"] as? String) ?? "Fix"
        }
        return a
    }
}

/// Pushback: a quiet background check of an answer or note against the chat, the transcript and the code.
extension CallModel {
    func answerSignature(_ qi: Int) -> String { answerText(qi) + "\u{1}" + q[qi].note + "\u{1}" + q[qi].other }

    func scheduleChecks() {
        guard live, Labs.on(.pushback) || Labs.on(.crossQuestion) else { return }
        for k in q.indices where answered(k) || !q[k].note.isEmpty {
            let sig = answerSignature(k)
            if checkedSig[k] == sig { continue }
            checkedSig[k] = sig
            runCheck(k, sig)
        }
    }

    private func runCheck(_ qi: Int, _ sig: String) {
        oneShots["check\(qi)"]?.cancel()
        let cross = Labs.on(.crossQuestion)
        let prompt = """
        You double-check a user's answer to a question an AI coding agent asked them. Report only real problems you can point to evidence for:
        - the picked answer or note contradicts something the user said or agreed to in the chat;
        - the note contradicts the picked answer, or asks for something that does not exist in the code (check with Grep);
        - the answer contradicts a decision recorded earlier in the agent's transcript.
        \(cross ? "Also check every other question: report when this answer conflicts with another question's answer, or when another question is already answered by what the user said in a chat. Use that question's number for q." : "Only report about Q\(qi + 1).")
        Do not restate the options, give advice, or report style issues. If nothing is wrong, return an empty list.

        """ + checkContext(cross ? nil : qi)
        let dir = (request.transcriptPath as NSString).deletingLastPathComponent
        oneShots["check\(qi)"] = OneShot.run(prompt, schema: warningSchema, cwd: request.cwd, readDirs: [request.cwd, dir]) { [weak self] out in
            guard let self, self.live, self.answerSignature(qi) == sig else { return }
            self.oneShots["check\(qi)"] = nil
            self.addCost(out.cost)
            let found = parseWarnings(out.data, count: self.q.count)
            withAnimation(Motion.quick) {
                self.warnings = self.warnings.filter { $0.source != "check\(qi)" }
                self.warnings += found.map { (source: "check\(qi)", w: $0) }.map { SourcedWarning(source: $0.source, w: $0.w) }
            }
        }
    }

    func applyWarning(_ id: UUID) {
        guard let k = warnings.firstIndex(where: { $0.w.id == id }) else { return }
        let w = warnings[k].w
        if let tool = w.fixTool {
            var a = w.fixArgs
            a["q"] = w.q + 1
            lastChatQ = w.q
            _ = perform(tool, a)
        }
        withAnimation(Motion.quick) { _ = warnings.remove(at: k) }
    }

    func dismissWarning(_ id: UUID) { withAnimation(Motion.quick) { warnings.removeAll { $0.w.id == id } } }

    func addCost(_ c: Double) { if c > 0 { cost += c } }
}

struct SourcedWarning: Identifiable {
    let source: String
    let w: AnswerWarning
    var id: UUID { w.id }
}

struct WarningList: View {
    @ObservedObject var call: CallModel
    let i: Int
    var body: some View {
        let ws = call.warnings.filter { $0.w.q == i }
        if !ws.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(ws) { s in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundColor(T.note)
                        Text(s.w.text).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        if let l = s.w.fixLabel, call.live { LinkButton(title: l) { animate { call.applyWarning(s.id) } } }
                        Button { call.dismissWarning(s.id) } label: { Image(systemName: "xmark").font(.caption) }.buttonStyle(.plain).pointer().help("Dismiss")
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(T.note.opacity(0.10)))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(T.note.opacity(0.45)))
                    .transition(.opacity)
                }
            }
        }
    }
}
