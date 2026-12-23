import SwiftUI

struct AnswerWarning: Identifiable {
    let id = UUID()
    let q: Int
    let text: String
    var also: [Int] = []
    var quote = ""
    var place = ""
    var fixLabel: String?
    var fixTool: String?
    var fixArgs: [String: Any] = [:]
}

let warningSchema: [String: Any] = [
    "type": "object", "required": ["warnings"],
    "properties": ["warnings": ["type": "array", "items": [
        "type": "object", "required": ["q", "text", "also", "place", "quote", "fix_tool"],
        "properties": [
            "q": ["type": "integer", "description": "Question number the warning is about, from 1."],
            "also": ["type": "array", "items": ["type": "integer"], "description": "Other question numbers whose answers this depends on; empty when none."],
            "text": ["type": "string", "description": "One or two plain sentences: what looks wrong and the evidence."],
            "place": ["type": "string", "enum": ["chat", "transcript", "code", "answers"], "description": "Where the evidence is."],
            "quote": ["type": "string", "description": "The words that prove it, copied exactly from that place, 4 to 25 words."],
            "fix_label": ["type": "string", "description": "Short button text for the fix, like \"Pick 2 instead\"."],
            "fix_tool": ["type": "string", "enum": ["none", "select_options", "set_other", "set_note"]],
            "fix_args": ["type": "string", "description": "JSON object of arguments for fix_tool, for example {\"options\":[\"2\"]} or {\"text\":\"...\",\"mode\":\"replace\"}."],
        ]]]],
]

func parseWarnings(_ data: [String: Any]?, count: Int) -> [AnswerWarning] {
    ((data?["warnings"] as? [[String: Any]]) ?? []).compactMap { w in
        guard let n = w["q"] as? Int, (1...count).contains(n), let t = w["text"] as? String, !t.isEmpty else { return nil }
        var a = AnswerWarning(q: n - 1, text: t)
        a.also = (w["also"] as? [Int] ?? []).map { $0 - 1 }.filter { (0..<count).contains($0) && $0 != n - 1 }
        a.quote = w["quote"] as? String ?? ""
        a.place = w["place"] as? String ?? ""
        if let tool = w["fix_tool"] as? String, tool != "none",
           let args = (w["fix_args"] as? String).flatMap({ try? JSONSerialization.jsonObject(with: Data($0.utf8)) }) as? [String: Any] {
            a.fixTool = tool; a.fixArgs = args; a.fixLabel = (w["fix_label"] as? String) ?? "Fix"
        }
        return a
    }
}

/// Letters and digits only, so quoting marks, line breaks and JSON escapes do not hide a match.
func plainText(_ s: String) -> String {
    String(s.replacingOccurrences(of: "\\n", with: " ").lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
}

/// Whether a file holds these words, comparing only ASCII letters and digits. One pass over the mapped file, so a transcript of any size stays off the heap.
func fileSays(_ path: String, _ quote: String) -> Bool {
    func keep(_ b: UInt8) -> UInt8? { b >= 97 && b <= 122 || b >= 48 && b <= 57 ? b : b >= 65 && b <= 90 ? b + 32 : nil }
    let want = quote.utf8.compactMap(keep)
    guard want.count >= 6, let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe) else { return false }
    var back = [Int](repeating: 0, count: want.count)
    var k = 0
    for i in 1..<want.count {
        while k > 0, want[i] != want[k] { k = back[k - 1] }
        if want[i] == want[k] { k += 1 }
        back[i] = k
    }
    return data.withUnsafeBytes { (buf: UnsafeRawBufferPointer) -> Bool in
        var at = 0, i = 0
        while i < buf.count {
            let b = buf[i]
            i += 1
            if b == 92 { i += 1; continue }
            guard let c = keep(b) else { continue }
            while at > 0, c != want[at] { at = back[at - 1] }
            if c == want[at] { at += 1 }
            if at == want.count { return true }
        }
        return false
    }
}

/// Pushback: a quiet background check of an answer or note against the chat, the transcript and the code.
extension CallModel {
    func answerSignature(_ qi: Int) -> String { answerText(qi) + "\u{1}" + q[qi].note.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The answer plus how far the chat has come, because a new reply can settle or raise a contradiction.
    private func checkSignature(_ qi: Int) -> String {
        answerSignature(qi) + "\u{1}\(threads[qi].filter { $0.mine }.count)"
    }

    /// Warnings that still describe the answers as they are now, from checks that are switched on.
    var visibleWarnings: [SourcedWarning] {
        warnings.filter { w in
            (Labs.on(.pushback) || Labs.on(.crossQuestion))
                && w.basis.allSatisfy { answerSignature($0.key) == $0.value }
                && !(waved[w.w.q] ?? []).contains { $0.answer == answerSignature(w.w.q) && sameWarning($0.w, w.w) }
        }
    }

    func sourced(_ found: [AnswerWarning], _ source: String, _ asked: Int?, _ at: [String]) -> [SourcedWarning] {
        found.map { w in
            let on = Set([w.q] + w.also + (asked.map { [$0] } ?? []))
            return SourcedWarning(source: source, w: w, basis: Dictionary(uniqueKeysWithValues: on.map { ($0, at[$0]) }))
        }
    }

    func scheduleChecks() {
        warnings.removeAll { w in !w.basis.allSatisfy { answerSignature($0.key) == $0.value } }
        guard live, Labs.on(.pushback) || Labs.on(.crossQuestion) else { return }
        for k in q.indices {
            guard answered(k) || !q[k].note.isEmpty else {
                oneShots["check\(k)"]?.cancel(); oneShots["check\(k)"] = nil; checkedSig[k] = nil
                continue
            }
            if threads[k].contains(where: { $0.live }) { continue }
            let sig = checkSignature(k)
            if checkedSig[k] == sig { continue }
            checkedSig[k] = sig
            runCheck(k, sig)
        }
    }

    private func runCheck(_ qi: Int, _ sig: String) {
        oneShots["check\(qi)"]?.cancel()
        let cross = Labs.on(.crossQuestion) && q.count > 1, push = Labs.on(.pushback)
        guard push || cross else { return }
        let own = """
        - the picked answer or note goes against something the user themselves said or agreed to in the chat, and they did not change their mind later;
        - the note contradicts the picked answer, or asks for something that does not exist in the code (check with Grep);
        - the answer goes against a decision the user made earlier in the agent's transcript, unless this question was asked to reopen it.
        """
        let others = "- this answer cannot hold together with another question's answer, or another unanswered question is already answered by what the user said in a chat (use that question's number for q, and list the questions involved in also)."
        let prompt = """
        You double-check the user's current answer to Q\(qi + 1), a question an AI coding agent asked them. Report a problem only when the user would say "right, I did not mean that":
        \([push ? own : "", cross ? others : ""].filter { !$0.isEmpty }.joined(separator: "\n"))
        Not problems: picking something other than the recommended option or the assistant's suggestion; the newest thing the user said replacing an older one; a question left unanswered; a downside the option states, unless the user ruled that downside out; wording and style. The assistant's opinions are not the user's decisions.
        Every report needs the exact words that prove it in quote. If you cannot quote them, do not report it. Usually nothing is wrong and the list is empty.
        \(cross ? "" : "Only report about Q\(qi + 1).")

        """ + checkContext(cross ? nil : qi)
        let dir = (request.transcriptPath as NSString).deletingLastPathComponent
        let at = q.indices.map { answerSignature($0) }
        oneShots["check\(qi)"] = OneShot.run(prompt, schema: warningSchema, cwd: request.cwd, readDirs: [request.cwd, dir]) { [weak self] out in
            guard let self, self.live else { return }
            self.addCost(out.cost)
            guard self.checkedSig[qi] == sig else { return }
            self.oneShots["check\(qi)"] = nil
            guard out.data != nil else { self.checkedSig[qi] = nil; return }
            self.keepProven(parseWarnings(out.data, count: self.q.count)) { found in
                guard self.checkedSig[qi] == sig else { return }
                withAnimation(Motion.quick) { 
                    // A newer look at this question replaces what older checks of the others said about it.
                    self.warnings = self.warnings.filter { $0.source != "check\(qi)" && $0.w.q != qi && !$0.w.also.contains(qi) }
                        + self.sourced(found, "check\(qi)", qi, at)
                }
            }
        }
    }

    /// Drops a warning whose quote is not where it says it is; small models sometimes make the evidence up.
    func keepProven(_ found: [AnswerWarning], done: @escaping ([AnswerWarning]) -> Void) {
        guard !found.isEmpty else { done([]); return }
        let here = plainText(threads.flatMap { $0 }.filter { $0.action == nil }.map(\.text).joined(separator: " ")
            + q.indices.map { answerText($0) + " " + q[$0].note }.joined(separator: " ") + questionsBlock(request))
        let path = request.transcriptPath
        DispatchQueue.global(qos: .utility).async {
            let ok = found.filter { w in
                let quote = plainText(w.quote)
                guard quote.count >= 6 else { return false }
                if w.place == "code" { return true }
                if here.contains(quote) { return true }
                return fileSays(path, w.quote)
            }
            DispatchQueue.main.async { done(ok) }
        }
    }

    func applyWarning(_ id: UUID) {
        guard let k = warnings.firstIndex(where: { $0.w.id == id }) else { return }
        let w = warnings[k].w
        if let tool = w.fixTool {
            var a = w.fixArgs
            a["q"] = w.q + 1
            lastChatQ = w.q
            let r = perform(tool, a)
            if !r.ok { flash = "That fix no longer fits this question." }
        }
        withAnimation(Motion.quick) { warnings.removeAll { $0.w.id == id } }
    }

    /// Closing a warning means "I know": the same point is not made again until that answer changes.
    func dismissWarning(_ id: UUID) {
        guard let w = warnings.first(where: { $0.w.id == id })?.w else { return }
        withAnimation(Motion.quick) { waved[w.q, default: []].append((answerSignature(w.q), w)); warnings.removeAll { $0.w.id == id } }
    }

    /// The same point in other words: the quotes overlap, or most of the wording does.
    private func sameWarning(_ a: AnswerWarning, _ b: AnswerWarning) -> Bool {
        let qa = plainText(a.quote), qb = plainText(b.quote)
        if !qa.isEmpty, !qb.isEmpty, qa.contains(qb) || qb.contains(qa) { return true }
        func words(_ s: String) -> Set<String> { Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 3 }) }
        let wa = words(a.text), wb = words(b.text)
        return Double(wa.intersection(wb).count) / Double(max(1, wa.union(wb).count)) >= 0.5
    }

    func addCost(_ c: Double) { if c > 0 { cost += c } }
}

struct SourcedWarning: Identifiable {
    let source: String
    let w: AnswerWarning
    /// The answers it was made for, by question; it shows only while they are unchanged.
    let basis: [Int: String]
    var id: UUID { w.id }
}

struct WarningList: View {
    @ObservedObject var call: CallModel
    @ObservedObject var labs = Labs.shared
    let i: Int
    var body: some View {
        let ws = call.visibleWarnings.filter { $0.w.q == i }
        if !ws.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(ws) { s in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundColor(T.note)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(inlineMarkdown(s.w.text)).fixedSize(horizontal: false, vertical: true)
                            if let l = s.w.fixLabel, call.live { LinkButton(title: l) { animate { call.applyWarning(s.id) } } }
                        }
                        Spacer(minLength: 8)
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
