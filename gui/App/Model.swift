import SwiftUI
import Combine

let skippedAnswer = "(skipped: the user chose not to answer this question)"

struct QState {
    var picked = Set<Int>()
    var other = ""
    var note = ""
    var previewOpen: Int? = nil
    var flagged = false
    var reason = ""
    var input = ""
    var drafting = false
    var draftedAt = -1
    var noteEdited = false
    var drafted = false
    var noteBackup: String? = nil
}

struct PastedText: Identifiable {
    let id = UUID()
    let text: String
    var lines: Int { text.split(separator: "\n", omittingEmptySubsequences: false).count }
    var bytes: Int { text.utf8.count }
    var label: String { "Pasted · \(lines) lines · " + (bytes >= 1024 ? String(format: "%.1f KB", Double(bytes) / 1024) : "\(bytes) B") }
}

struct ChatMsg: Identifiable {
    let id = UUID()
    let mine: Bool
    var text: String
    let time = Date()
    var live = false
    var req: Int? = nil
    var failed = false
    var tool: String? = nil
    var images: [String] = []
    var pasted: [PastedText] = []
}

enum CallState { case pending, answered, cancelled, released }

final class CallModel: ObservableObject, Identifiable {
    let id = UUID()
    let request: Request
    let arrival = Date()
    var lastAlert: Date
    let fd: Int32
    @Published var state = CallState.pending
    var late: Bool { request.late == true }
    /// A late question that came after an idle release stays quiet: no window, sound or nag.
    var parked = false
    @Published var q: [QState]
    @Published var tab = 0
    @Published var reviewEditing = Set<Int>()
    @Published var sendBackOpen = false
    @Published var threads: [[ChatMsg]]
    @Published var flash: String? {
        didSet {
            guard let f = flash else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in if self?.flash == f { self?.flash = nil } }
        }
    }
    @Published var attachments: [String: [Attachment]] = [:]
    @Published var pastes: [String: [PastedText]] = [:]
    @Published var unread = 0
    @Published var kbFocus: [Int: Int] = [:]
    @Published var noteOpen: Set<Int> = []
    @Published var noteCue: [Int: Int] = [:]
    @Published var waitingOn: [Int: String] = [:]
    var keyHandlers: [Int: (String) -> Bool] = [:]
    @Published var bigImage: String?
    private var dirPath: String?
    private var agent: SideAgent?
    private var sessionId = ""
    private var nextReq = 0
    private var reqs: [Int: (q: Int, kind: String)] = [:]
    private var buffers: [Int: String] = [:]
    private var streamBuf: [Int: String] = [:]
    private var streamFlushQueued = false
    private var lastChatQ = 0

    init(request: Request, fd: Int32) {
        self.request = request
        self.fd = fd
        lastAlert = arrival
        q = Array(repeating: QState(), count: request.questions.count)
        threads = Array(repeating: [], count: request.questions.count)
    }

    // MARK: pasted images

    private var callDir: String {
        if let d = dirPath { return d }
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        let d = "\(huddleHome)/calls/\(f.string(from: arrival))-\(request.sessionId.prefix(8))"
        try? FileManager.default.createDirectory(atPath: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        dirPath = d
        return d
    }

    func addImage(_ data: Data, _ key: String) {
        guard let img = NSImage(data: data) else { return }
        let n = (attachments[key]?.count ?? 0) + 1
        var path = "\(callDir)/\(key.replacingOccurrences(of: ".", with: "-"))-\(n).png"
        var k = n
        while FileManager.default.fileExists(atPath: path) { k += 1; path = "\(callDir)/\(key.replacingOccurrences(of: ".", with: "-"))-\(k).png" }
        guard (try? data.write(to: URL(fileURLWithPath: path))) != nil else { return }
        attachments[key, default: []].append(Attachment(path: path, image: img))
    }

    func removeImage(_ key: String, _ id: UUID) {
        if let a = attachments[key]?.first(where: { $0.id == id }) { try? FileManager.default.removeItem(atPath: a.path) }
        attachments[key]?.removeAll { $0.id == id }
    }

    func imagePaths(_ key: String) -> [String] { (attachments[key] ?? []).map { $0.path } }

    /// The text plus one `[image: path]` line per pasted image, which is how the agent gets at them.
    func withImages(_ key: String, _ text: String) -> String {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = imagePaths(key).map { "[image: \($0)]" }
        return ([t].filter { !$0.isEmpty } + lines).joined(separator: "\n")
    }

    // MARK: side agent

    private func ask(_ qi: Int, _ kind: String, _ text: String, images: [String] = []) -> Int? {
        if let a = agent, a.model != Prefs.model || a.effort != Prefs.effort {
            sessionId = a.sessionId
            a.stop()
            agent = nil
        }
        if agent == nil {
            agent = SideAgent(request: request, model: Prefs.model, effort: Prefs.effort, resume: sessionId)
            agent?.onEvent = { [weak self] r, k, t in self?.handle(r, k, t) }
        }
        guard let a = agent else { return nil }
        let id = nextReq
        nextReq += 1
        reqs[id] = (qi, kind)
        if kind == "chat" { lastChatQ = qi }
        a.send(id, text, images: images)
        return id
    }

    func askAdvisor(_ qi: Int) {
        let brief = """
        Consult the advisor agent about this question: spawn it with the Agent tool (subagent_type "advisor"). Give it the question, every option with its description and preview, and any transcript context it needs (look that up first). Ask for a candid verdict on which option or options hold up and why, and what the user should watch for. Then reply with the advisor's opinion, then your own, and say where you disagree. End with a PICK line if one option is clearly best.
        """
        sendChat(qi, "Ask the advisor for an opinion on this question and its choices.", body: brief)
    }

    func sendChat(_ qi: Int, _ text: String, body override: String? = nil) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = "q\(qi).chat"
        let pasted = pastes[key] ?? []
        guard live, !t.isEmpty || !(attachments[key] ?? []).isEmpty || !pasted.isEmpty else { return }
        let paths = imagePaths(key)
        var m = ChatMsg(mine: true, text: t)
        m.images = paths
        m.pasted = pasted
        pastes[key] = nil
        let body = ([override ?? t] + pasted.map { "[pasted text]\n" + $0.text }).filter { !$0.isEmpty }.joined(separator: "\n\n")
        threads[qi].append(m)
        threads[qi].append(ChatMsg(mine: false, text: "", live: true))
        q[qi].input = ""
        attachments["q\(qi).chat"] = nil
        if let id = ask(qi, "chat", "[Q\(qi + 1): \(header(qi))] \(body)", images: paths) {
            threads[qi][threads[qi].count - 1].req = id
        } else {
            fail(qi, "chat", "Could not start the assistant. Is the claude command installed?")
        }
    }

    func draftNote(_ qi: Int) {
        guard live, !q[qi].drafting, !threads[qi].isEmpty, !threads[qi].contains(where: { $0.live }) else { return }
        q[qi].drafting = true
        q[qi].draftedAt = threads[qi].count
        let ans = answerText(qi)
        if ask(qi, "note", "[DRAFT NOTE Q\(qi + 1): \(header(qi))] (user's current answer: \(ans.isEmpty ? "none yet" : ans)) Write the note.") == nil {
            fail(qi, "note", "Could not start the assistant.")
        }
    }

    func draftReason(_ qi: Int) {
        guard live, !q[qi].drafting, !threads[qi].isEmpty else { return }
        q[qi].drafting = true
        if ask(qi, "reason", "[DRAFT REASON Q\(qi + 1): \(header(qi))] Write why question \(qi + 1) should be asked differently.") == nil {
            fail(qi, "reason", "Could not start the assistant.")
        }
    }

    func undoDraft(_ qi: Int) {
        guard let old = q[qi].noteBackup else { return }
        q[qi].note = old
        q[qi].noteBackup = nil
        q[qi].drafted = false
        cueNote(qi, "Draft undone")
    }

    /// A note changed without the user typing in it: open the box and pulse it, and say so when the question pane is out of sight.
    func cueNote(_ qi: Int, _ message: String) {
        withAnimation(Motion.quick) { _ = noteOpen.insert(qi) }
        noteCue[qi, default: 0] += 1
        if LayoutState.shared.questionCollapsed || tab != qi && !single { flash = message }
    }

    func noteTyped(_ qi: Int) { q[qi].noteEdited = true; q[qi].drafted = false }

    private func fail(_ qi: Int, _ kind: String, _ text: String, req: Int? = nil) {
        if kind == "chat", let i = req.flatMap({ bubbleIndex(qi, $0, create: false) }) ?? threads[qi].lastIndex(where: { $0.live }) {
            threads[qi][i].text = text; threads[qi][i].live = false; threads[qi][i].failed = true
        } else {
            flash = text
        }
        q[qi].drafting = false
    }

    /// A turn the agent starts on its own, such as an advisor reporting back after the reply it was asked for ended, arrives with no request waiting.
    private func target(_ r: Int) -> (Int, String)? {
        if let t = reqs[r] { return t }
        return r == -1 ? (lastChatQ, "chat") : nil
    }

    /// The bubble a request is writing into; a reply goes to the message that caused it even when later messages already have bubbles below.
    private func bubbleIndex(_ qi: Int, _ r: Int, create: Bool) -> Int? {
        if let i = threads[qi].lastIndex(where: { $0.live && $0.req == r }) { return i }
        guard create else { return nil }
        threads[qi].append(ChatMsg(mine: false, text: "", live: true, req: r))
        return threads[qi].count - 1
    }

    /// Text is shown at a steady pace that speeds up with the backlog, so network bursts never make the bubble jump and it grows a few characters per frame.
    private func flushStream(all: Bool = false) {
        streamFlushQueued = false
        for (r, pending) in streamBuf where !pending.isEmpty {
            guard let (qi, _) = target(r) else { streamBuf[r] = nil; continue }
            let n = all ? pending.count : max(1, pending.count / 8)
            guard let i = bubbleIndex(qi, r, create: true) else { continue }
            let take = String(pending.prefix(n))
            streamBuf[r] = String(pending.dropFirst(take.count))
            threads[qi][i].text += take
            threads[qi][i].tool = nil
        }
        if all { streamBuf = [:] } else if streamBuf.values.contains(where: { !$0.isEmpty }) { queueFlush() }
    }

    private func queueFlush() {
        guard !streamFlushQueued else { return }
        streamFlushQueued = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 40) { [weak self] in self?.flushStream() }
    }

    /// A message boundary waits until the text before it has been shown.
    private func drainFirst(_ r: Int, _ kind: SideAgent.Kind, _ text: String) -> Bool {
        guard !(streamBuf[r] ?? "").isEmpty else { return false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 40) { [weak self] in self?.handle(r, kind, text) }
        return true
    }

    private func handle(_ r: Int, _ kind: SideAgent.Kind, _ text: String) {
        guard let (qi, rk) = target(r) else { return }
        if rk == "chat", kind == .done || kind == .split || kind == .error, drainFirst(r, kind, text) { return }
        if kind == .error { waitingOn[qi] = nil }
        switch (rk, kind) {
        case ("chat", .delta):
            streamBuf[r, default: ""] += text
            queueFlush()
        case ("chat", .waiting):
            waitingOn[qi] = text.isEmpty ? nil : text
        case ("chat", .split):
            if let i = bubbleIndex(qi, r, create: false) {
                threads[qi][i].live = false; threads[qi][i].tool = nil
                threads[qi].insert(ChatMsg(mine: false, text: "", live: true, req: r), at: i + 1)
            }
            if LayoutState.shared.chatCollapsed { unread += 1 }
        case ("chat", .tool):
            if let i = bubbleIndex(qi, r, create: r == -1) { threads[qi][i].tool = text }
        case ("chat", .done):
            reqs[r] = nil
            guard let i = bubbleIndex(qi, r, create: false) else { break }
            if r == -1 && threads[qi][i].text.isEmpty { threads[qi].remove(at: i); break }
            threads[qi][i].live = false; threads[qi][i].tool = nil
            if LayoutState.shared.chatCollapsed { unread += 1 }
        case (_, .delta):
            buffers[r, default: ""] += text
        case (_, .waiting): break
        case (_, .split):
            buffers[r, default: ""] += "\n\n"
        case ("note", .done), ("reason", .done):
            finishDraft(r, qi, rk)
        case (_, .error):
            fail(qi, rk, text, req: r)
            reqs[r] = nil
        default: break
        }
    }

    private func finishDraft(_ r: Int, _ qi: Int, _ kind: String) {
        let out = (buffers[r] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        buffers[r] = nil
        reqs[r] = nil
        q[qi].drafting = false
        let lastLine = out.split(separator: "\n").last.map(String.init) ?? ""
        if out.isEmpty || lastLine.trimmingCharacters(in: CharacterSet(charactersIn: "`.*_ ")) == "NONE" {
            flash = kind == "note" ? "Nothing to pass on from this discussion yet." : "Nothing in the discussion says what is wrong with the question."
            return
        }
        if kind == "note" {
            q[qi].noteBackup = q[qi].note
            q[qi].note = out
            q[qi].noteEdited = false
            q[qi].drafted = true
            cueNote(qi, "Drafted a note for Q\(qi + 1)")
        } else {
            q[qi].reason = out
        }
    }

    func stopAgent() { agent?.stop(); agent = nil }

    /// Stops the answer being written; the next message restarts the agent on the same conversation.
    func stopChat() {
        guard let a = agent else { return }
        sessionId = a.sessionId
        a.stop()
        agent = nil
        flushStream(all: true)
        waitingOn = [:]
        reqs = [:]
        buffers = [:]
        for k in threads.indices {
            for j in threads[k].indices where threads[k][j].live {
                threads[k][j].live = false
                threads[k][j].tool = nil
                threads[k][j].text += threads[k][j].text.isEmpty ? "(stopped)" : "\n\n(stopped)"
            }
            q[k].drafting = false
        }
    }

    var sessionName: String { request.title.isEmpty ? URL(fileURLWithPath: request.cwd).lastPathComponent : request.title }
    var repo: String { URL(fileURLWithPath: request.cwd).lastPathComponent }
    var shortId: String { "#" + request.sessionId.prefix(6) }
    var live: Bool { state == .pending }
    var single: Bool { q.count == 1 }

    func otherIndex(_ i: Int) -> Int { request.questions[i].options.count }

    func answerText(_ i: Int) -> String {
        let opts = request.questions[i].options
        var parts = q[i].picked.filter { $0 < opts.count }.sorted().map { opts[$0].label }
        let other = withImages("q\(i).other", q[i].other)
        if q[i].picked.contains(otherIndex(i)) && !other.isEmpty { parts.append(other) }
        return parts.joined(separator: ", ")
    }

    func answered(_ i: Int) -> Bool { !answerText(i).isEmpty }
    var answeredCount: Int { (0..<q.count).filter(answered).count }
    var skippedCount: Int { q.count - answeredCount }

    func header(_ i: Int) -> String {
        let h = request.questions[i].header ?? ""
        return h.isEmpty ? "Question \(i + 1)" : h
    }

    func select(_ i: Int, _ oi: Int) {
        let multi = request.questions[i].multiSelect ?? false
        if multi {
            if !q[i].picked.insert(oi).inserted { q[i].picked.remove(oi) }
        } else {
            q[i].picked = [oi]
            q[i].previewOpen = request.questions[i].options.indices.contains(oi) && request.questions[i].options[oi].preview != nil ? oi : nil
        }
    }

    func clear(_ i: Int) { q[i].picked = []; q[i].other = "" }

    func answerResponse() -> Response {
        var answers: [String: String] = [:]
        var notes: [String: [String: String]] = [:]
        for (i, question) in request.questions.enumerated() {
            let a = answerText(i)
            answers[question.question] = a.isEmpty ? skippedAnswer : a
            let n = withImages("q\(i).note", q[i].note)
            if !n.isEmpty { notes[question.question] = ["notes": n] }
        }
        return Response(kind: "answer", answers: answers, annotations: notes, reason: nil)
    }

    func sendBackResponse() -> Response? {
        var b = ""
        var kept: [String] = []
        for (i, question) in request.questions.enumerated() {
            let reason = q[i].reason.trimmingCharacters(in: .whitespacesAndNewlines)
            if q[i].flagged && !reason.isEmpty {
                b += "Question: \(question.question)\nWhat is wrong with it: \(reason)\n\n"
            } else if answered(i) {
                kept.append("- \(question.question) → \(answerText(i))")
            }
        }
        if b.isEmpty { return nil }
        if !kept.isEmpty { b += "The user's answers to the other questions, to keep when you ask again:\n" + kept.joined(separator: "\n") + "\n" }
        return Response(kind: "reframe", answers: nil, annotations: nil, reason: b)
    }
}

final class Store: ObservableObject {
    @Published var calls: [CallModel] = []
    @Published var selected: UUID?
    var now = Date()
    var onChange: (() -> Void)?
    var onArrival: (() -> Void)?
    var onEmpty: (() -> Void)?
    var onNag: (() -> Void)?
    private var timer: Timer?

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    var current: CallModel? { calls.first { $0.id == selected } }
    var waiting: Int { calls.filter { $0.live }.count }

    func add(_ request: Request, fd: Int32) {
        let c = CallModel(request: request, fd: fd)
        if c.late {
            let before = calls.count
            calls.removeAll { $0.state == .released && $0.request.sessionId == request.sessionId }
            c.parked = calls.count != before
        }
        calls.append(c)
        if !c.late, idleSeconds() >= idleReleaseSeconds {
            c.state = .released
            shutdown(fd, SHUT_RDWR)
            if selected == nil { selected = c.id }
            onChange?()
            return
        }
        if selected == nil { selected = c.id }
        if !c.parked { onArrival?() }
        onChange?()
    }

    /// Closing the socket with no answer makes the hook exit quietly, so Claude Code draws its own dialog, which Remote Control shows.
    func release(_ c: CallModel) {
        guard c.live, !c.late else { return }
        c.state = .released
        c.stopAgent()
        shutdown(c.fd, SHUT_RDWR)
    }

    /// The `huddle://open` link on Claude Code's dialog: bring the question for that session forward.
    func reveal(session: String?) {
        let match = calls.last { c in !c.state.isFinished && (session == nil || c.request.sessionId == session) }
            ?? calls.last { session == nil || $0.request.sessionId == session }
        if let match { selected = match.id }
    }

    func respond(_ c: CallModel, _ r: Response) {
        guard c.live, var data = try? JSONEncoder().encode(r) else { return }
        data.append(10)
        _ = writeAll(c.fd, data)
        shutdown(c.fd, SHUT_RDWR)
        c.state = .answered
        c.stopAgent()
        remove(c)
    }

    func dismiss(_ c: CallModel) { remove(c) }

    func remove(_ c: CallModel) {
        let wasSelected = selected == c.id
        calls.removeAll { $0.id == c.id }
        if wasSelected { selected = calls.first(where: { $0.live })?.id ?? calls.first?.id }
        onChange?()
        if calls.isEmpty { onEmpty?() }
    }

    func cancel(fd: Int32) {
        guard let c = calls.first(where: { $0.fd == fd && $0.live }) else { return }
        c.stopAgent()
        if c.late { remove(c); return }
        c.state = .cancelled
        onChange?()
    }

    func quitAll() {
        for c in calls { c.stopAgent(); if c.live { shutdown(c.fd, SHUT_RDWR) } }
    }

    private func tick() {
        now = Date()
        if idleSeconds() >= idleReleaseSeconds {
            let idle = calls.filter { $0.live && !$0.late }
            idle.forEach(release)
            if !idle.isEmpty { onChange?() }
        }
        var nag = false
        for c in calls where c.live && !c.parked && now.timeIntervalSince(c.lastAlert) >= Self.alertAfter { c.lastAlert = now; nag = true }
        if nag { onNag?() }
    }

    static let alertAfter: TimeInterval = 300
}

extension CallState {
    var isFinished: Bool { self != .pending }
}

/// Seconds since the last key, click or mouse move. A file named fake-idle in the Huddle home overrides it, for tests.
func idleSeconds() -> TimeInterval {
    if let t = try? String(contentsOfFile: huddleHome + "/fake-idle", encoding: .utf8), let v = Double(t.trimmingCharacters(in: .whitespacesAndNewlines)) { return v }
    return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
}
