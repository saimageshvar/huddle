import SwiftUI

/// Follow-through: after you answer, watch the agent's next turns in its transcript and say so when it goes against the answer.
final class FollowWatch: ObservableObject, Identifiable {
    enum Status: Equatable { case watching, checking, fine, deviates(String), ended }
    let id = UUID()
    let title: String
    let cwd: String
    let path: String
    let answers: String
    let started = Date()
    @Published var status = Status.watching
    var onChange: (() -> Void)?
    private var offset: UInt64
    private var lastSize: UInt64
    private var lastGrowth = Date()
    private var checks = 0
    private var lastCheck = Date()
    static let quiet = 20.0, busyCheck = 180.0
    private var timer: Timer?
    private var shot: OneShot?

    init(title: String, cwd: String, path: String, answers: String) {
        self.title = title; self.cwd = cwd; self.path = path; self.answers = answers
        offset = FollowWatch.size(path)
        lastSize = offset
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.tick() }
    }

    static func size(_ p: String) -> UInt64 { (try? FileManager.default.attributesOfItem(atPath: p)[.size] as? UInt64) ?? 0 }

    var alerting: Bool { if case .deviates = status { return true } else { return false } }

    func stop() { timer?.invalidate(); timer = nil; shot?.cancel(); if !alerting { status = .ended }; onChange?() }

    private func tick() {
        guard status == .watching || status == .fine else { return }
        if Date().timeIntervalSince(started) > 1800 || checks >= 2 { stop(); return }
        let s = FollowWatch.size(path)
        if s != lastSize { lastSize = s; lastGrowth = Date() }
        let rested = Date().timeIntervalSince(lastGrowth) > Self.quiet, long = Date().timeIntervalSince(lastCheck) > Self.busyCheck
        guard s > offset + 2000, rested || long else { return }
        check(upTo: s)
    }

    private func check(upTo end: UInt64) {
        guard let h = FileHandle(forReadingAtPath: path) else { return }
        h.seek(toFileOffset: offset)
        let data = h.readData(ofLength: Int(min(end - offset, 400_000)))
        try? h.close()
        offset = end
        checks += 1
        lastCheck = Date()
        status = .checking
        let text = String(decoding: data, as: UTF8.self).suffix(60_000)
        let prompt = """
        The user answered an AI coding agent's questions. Below are their answers and notes, then the raw transcript lines (JSONL) the agent wrote since. Decide whether the agent is acting against the user's answers or ignoring a note. Report only clear, evidenced deviations; ordinary progress is fine.

        Answers:
        \(answers)

        Transcript since the answer:
        \(text)
        """
        let schema: [String: Any] = ["type": "object", "required": ["deviates", "summary"], "properties": [
            "deviates": ["type": "boolean"], "summary": ["type": "string", "description": "One sentence with the evidence when it deviates, else empty."]]]
        shot = OneShot.run(prompt, schema: schema, cwd: cwd) { [weak self] out in
            guard let self else { return }
            guard self.timer != nil else { return }
            if out.data?["deviates"] as? Bool == true, let s = out.data?["summary"] as? String, !s.isEmpty {
                self.status = .deviates(s)
                self.timer?.invalidate()
            } else {
                self.status = .fine
            }
            self.onChange?()
        }
        if shot == nil { status = .fine }
    }
}

extension Store {
    func startWatch(_ c: CallModel, _ r: Response) {
        guard Labs.on(.followThrough), r.kind == "answer", !c.request.transcriptPath.isEmpty else { return }
        var lines: [String] = []
        for (i, q) in c.request.questions.enumerated() {
            lines.append("Q\(i + 1) \(q.question) → \(r.answers?[q.question] ?? "")")
            if let n = r.annotations?[q.question]?["notes"] { lines.append("   note: \(n)") }
        }
        let w = FollowWatch(title: c.sessionName, cwd: c.request.cwd, path: c.request.transcriptPath, answers: lines.joined(separator: "\n"))
        for old in watches where old.path == w.path { old.stop() }
        watches.removeAll { $0.path == w.path }
        w.onChange = { [weak self, weak w] in
            self?.objectWillChange.send()
            if w?.status == .ended { self?.watches.removeAll { $0.id == w?.id } }
            self?.onChange?()
        }
        watches.append(w)
    }

    var watchAlerts: Int { watches.filter { $0.alerting }.count }

    func endWatch(_ w: FollowWatch) { w.stop(); watches.removeAll { $0.id == w.id }; onChange?() }
}

struct WatchRow: View {
    @ObservedObject var store: Store
    @ObservedObject var w: FollowWatch
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon).foregroundColor(w.alerting ? T.note : T.muted)
            VStack(alignment: .leading, spacing: 3) {
                Text(w.title).fontWeight(.medium).lineLimit(1)
                Text(caption).font(.caption).foregroundColor(w.alerting ? T.ink : T.muted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Button { store.endWatch(w) } label: { Image(systemName: "xmark").font(.caption) }.buttonStyle(.plain).pointer().help("Stop watching")
        }.padding(.horizontal, 16).padding(.vertical, 10)
    }

    var icon: String {
        switch w.status {
        case .deviates: return "exclamationmark.triangle.fill"
        case .fine: return "checkmark.circle"
        case .checking: return "hourglass"
        default: return "eye"
        }
    }

    var caption: String {
        switch w.status {
        case .watching: return "Watching what the agent does with your answer"
        case .checking: return "Checking the agent's latest turns…"
        case .fine: return "Following your answer so far"
        case .deviates(let s): return "May be going against your answer: " + s
        case .ended: return "Done watching"
        }
    }
}
