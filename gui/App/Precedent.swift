import SwiftUI

/// Precedent: how you answered similar questions before. Kept in ~/.huddle/precedents.jsonl and matched locally, no model call.
struct Precedent: Identifiable {
    let id = UUID()
    let time: Date
    let repo: String
    let question: String
    let answer: String
    let note: String
    let score: Double
}

enum Precedents {
    static let path = huddleHome + "/precedents.jsonl"

    static func words(_ s: String) -> Set<String> {
        Set(s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 3 })
    }

    static func record(_ c: CallModel, _ r: Response) {
        guard Labs.on(.precedent), r.kind == "answer" else { return }
        var out = Data()
        for (i, q) in c.request.questions.enumerated() {
            let a = r.answers?[q.question] ?? ""
            guard !a.isEmpty, a != skippedAnswer else { continue }
            let e: [String: Any] = ["time": Date().timeIntervalSince1970, "repo": c.repo, "question": q.question,
                                    "options": q.options.map { $0.label }, "answer": a, "note": c.q[i].note]
            if let d = try? JSONSerialization.data(withJSONObject: e) { out.append(d); out.append(10) }
        }
        guard !out.isEmpty else { return }
        if let h = FileHandle(forWritingAtPath: path) { h.seekToEndOfFile(); h.write(out); try? h.close() }
        else { FileManager.default.createFile(atPath: path, contents: out, attributes: [.posixPermissions: 0o600]) }
    }

    static func matches(_ q: Question) -> [Precedent] {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return [] }
        let mine = words(q.question + " " + q.options.map { $0.label }.joined(separator: " "))
        guard !mine.isEmpty else { return [] }
        var found: [Precedent] = []
        for line in text.split(separator: "\n") {
            guard let e = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
                  let qq = e["question"] as? String else { continue }
            let theirs = words(qq + " " + ((e["options"] as? [String]) ?? []).joined(separator: " "))
            let score = Double(mine.intersection(theirs).count) / Double(max(1, mine.union(theirs).count))
            if score >= 0.25 {
                found.append(Precedent(time: Date(timeIntervalSince1970: e["time"] as? Double ?? 0), repo: e["repo"] as? String ?? "",
                                       question: qq, answer: (e["answer"] as? String ?? "").replacingOccurrences(of: " (Recommended)", with: ""), note: e["note"] as? String ?? "", score: score))
            }
        }
        var seen = Set<String>()
        return Array(found.sorted { $0.score == $1.score ? $0.time > $1.time : $0.score > $1.score }.filter { seen.insert($0.question + "\u{1}" + $0.answer).inserted }.prefix(3))
    }
}

extension CallModel {
    func precedents(_ qi: Int) -> [Precedent] {
        if let p = precedentCache[qi] { return p }
        let p = Precedents.matches(request.questions[qi])
        precedentCache[qi] = p
        return p
    }

    /// Sent once per question with the first chat message about it.
    func takePrecedentsForChat(_ qi: Int) -> String {
        guard Labs.on(.precedent), !precedentSent.contains(qi) else { return "" }
        precedentSent.insert(qi)
        let p = precedents(qi)
        guard !p.isEmpty else { return "" }
        return "\n\n<huddle_precedent>How the user answered similar questions before (weigh them, do not assume they apply):\n"
            + p.map { "- \"\($0.question)\" → \($0.answer)" + ($0.note.isEmpty ? "" : " (note: \($0.note.prefix(200)))") }.joined(separator: "\n") + "\n</huddle_precedent>"
    }
}

struct PrecedentCard: View {
    @ObservedObject var call: CallModel
    @ObservedObject var labs = Labs.shared
    let i: Int
    var body: some View {
        if labs.enabled.contains(.precedent) {
            let ps = call.precedents(i)
            if !ps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Last time", systemImage: "clock.arrow.circlepath").font(.caption.weight(.semibold)).foregroundColor(T.muted)
                    ForEach(ps) { p in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("You chose “\(p.answer)”").fontWeight(.medium)
                            Text("for “\(p.question.replacingOccurrences(of: "`", with: ""))” · \(p.repo) · \(p.time.formatted(date: .abbreviated, time: .omitted))")
                                .font(.caption).foregroundColor(T.muted).lineLimit(2)
                            if !p.note.isEmpty { Text("Note: " + p.note).font(.caption).foregroundColor(T.muted).lineLimit(2) }
                        }
                    }
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(T.border))
            }
        }
    }
}
