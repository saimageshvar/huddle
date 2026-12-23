import SwiftUI

/// Explain terms: ticket ids, finding ids and code terms in the question, each a chip that opens a short explanation.
enum Terms {
    private static let pattern = try! NSRegularExpression(pattern: #"\b[A-Z][A-Z0-9]{1,9}-\d+\b|`([^`\n]{2,60})`"#)

    private static let common = ["UTF-", "SHA-", "ISO-", "HTTP-", "AES-", "MD-", "RSA-"]

    static func find(_ q: Question) -> [String] {
        let s = q.question + "\n" + q.options.map { $0.label + " " + ($0.description ?? "") }.joined(separator: "\n")
        var out: [String] = []
        for m in pattern.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            let r = Range(m.range(at: 1), in: s) ?? Range(m.range, in: s)!
            let t = String(s[r])
            if !out.contains(t) && !common.contains(where: { t.hasPrefix($0) }) { out.append(t) }
        }
        return Array(out.prefix(8))
    }
}

extension CallModel {
    func explain(_ term: String) {
        guard termAnswers[term] == nil || termFailed.contains(term) else { return }
        termFailed.remove(term)
        termAnswers[term] = ""
        let prompt = """
        Explain the term "\(term)" as used in the question below, for a busy engineer, in at most three short sentences: what it is (by its title if it is a ticket or finding), and why it matters for this question. Look it up in the main agent's transcript (Grep it, small result limit) and the working directory as needed. If you cannot find it, say so instead of guessing.

        """ + checkContext(nil)
        let dir = (request.transcriptPath as NSString).deletingLastPathComponent
        let schema: [String: Any] = ["type": "object", "required": ["explanation"], "properties": ["explanation": ["type": "string"]]]
        oneShots["term:" + term] = OneShot.run(prompt, schema: schema, cwd: request.cwd, readDirs: [request.cwd, dir]) { [weak self] out in
            guard let self else { return }
            self.oneShots["term:" + term] = nil
            self.addCost(out.cost)
            let found = out.data?["explanation"] as? String
            if found == nil { self.termFailed.insert(term) }
            self.termAnswers[term] = found ?? (out.error ?? "No answer.") + " Click the term to try again."
        }
        if oneShots["term:" + term] == nil { termFailed.insert(term); termAnswers[term] = "Could not start the lookup." }
    }
}

struct TermChips: View {
    @ObservedObject var call: CallModel
    @ObservedObject var labs = Labs.shared
    let i: Int
    var body: some View {
        if labs.enabled.contains(.termLookup) {
            let terms = Terms.find(call.request.questions[i])
            if !terms.isEmpty {
                FlowRow(spacing: 6) {
                    Text("Explain:").font(.caption).foregroundColor(T.muted).padding(.vertical, 3)
                    ForEach(terms, id: \.self) { t in TermChip(call: call, term: t) }
                }
            }
        }
    }
}

struct TermChip: View {
    @ObservedObject var call: CallModel
    let term: String
    @StateObject private var open = Flag()
    var body: some View {
        Button { call.explain(term); open.on = true } label: {
            Text(term).font(.caption.monospaced()).lineLimit(1)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(T.border, style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
        }.buttonStyle(.plain).pointer()
        .popover(isPresented: Binding(get: { open.on }, set: { open.on = $0 }), arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                Text(term).font(.headline.monospaced())
                if let a = call.termAnswers[term], !a.isEmpty {
                    Text(a).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                } else {
                    HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Looking it up…").foregroundColor(T.muted) }
                }
            }.padding(14).frame(width: 340, alignment: .leading)
        }
    }
}
