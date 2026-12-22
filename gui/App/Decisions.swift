import Foundation

/// One question you closed, kept in ~/.huddle/decisions.jsonl while a lab that reads it is on. Never leaves this Mac.
struct Decision: Codable, Identifiable {
    var id = UUID().uuidString
    var time: Double
    var session: String
    var title: String
    var repo: String
    var branch: String
    var cwd: String
    var header: String
    var question: String
    var options: [String]
    var picked: [Int]
    var recommended: Int?
    var answer: String
    var note: String
    var seconds: Double
    /// answer, reframe or dismiss
    var kind: String
    var date: Date { Date(timeIntervalSince1970: time) }
}

final class Decisions: ObservableObject {
    static let shared = Decisions()
    static let path = huddleHome + "/decisions.jsonl"
    @Published private(set) var all: [Decision] = []

    private init() { load() }

    func load() {
        let text = (try? String(contentsOfFile: Decisions.path, encoding: .utf8)) ?? ""
        all = text.split(separator: "\n").compactMap { try? JSONDecoder().decode(Decision.self, from: Data($0.utf8)) }
    }

    func record(_ c: CallModel, _ r: Response) {
        guard Labs.shared.active.contains(where: { $0.usesDecisions }) else { return }
        var new: [Decision] = []
        for (i, q) in c.request.questions.enumerated() {
            if r.kind == "answer" && !c.answered(i) { continue }
            if r.kind == "reframe" && !c.q[i].flagged { continue }
            new.append(Decision(time: Date().timeIntervalSince1970, session: c.request.sessionId, title: c.sessionName, repo: c.repo, branch: c.request.branch,
                                cwd: c.request.cwd, header: c.header(i), question: q.question, options: q.options.map { cleanLabel($0.label).0 },
                                picked: r.kind == "answer" ? c.q[i].picked.sorted() : [], recommended: q.options.firstIndex { cleanLabel($0.label).1 },
                                answer: r.kind == "answer" ? c.answerText(i) : r.kind == "reframe" ? c.q[i].reason : "",
                                note: r.annotations?[q.question]?["notes"] ?? "", seconds: Date().timeIntervalSince(c.arrival), kind: r.kind))
        }
        append(new)
    }

    func append(_ new: [Decision]) {
        var out = Data()
        for d in new { if let j = try? JSONEncoder().encode(d) { out.append(j); out.append(10) } }
        guard !out.isEmpty else { return }
        all += new
        if let h = FileHandle(forWritingAtPath: Decisions.path) { h.seekToEndOfFile(); h.write(out); try? h.close() }
        else { FileManager.default.createFile(atPath: Decisions.path, contents: out, attributes: [.posixPermissions: 0o600]) }
    }

    func remove(_ id: String) {
        all.removeAll { $0.id == id }
        let text = all.compactMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) + "\n" }.joined()
        try? text.write(toFile: Decisions.path, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Decisions.path)
    }
}
