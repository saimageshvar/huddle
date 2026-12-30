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
    var draftStatus: String? = nil
    var draftQueued = false
    var draftRetried = false
    var draftSeq = 0
}

struct PastedText: Identifiable {
    let id = UUID()
    let text: String
    var lines: Int { text.split(separator: "\n", omittingEmptySubsequences: false).count }
    var bytes: Int { text.utf8.count }
    var label: String { "Pasted · \(lines) lines · " + (bytes >= 1024 ? String(format: "%.1f KB", Double(bytes) / 1024) : "\(bytes) B") }
}

struct ChatStep: Identifiable { let id: String; let label: String; var done = false }

struct ChatMsg: Identifiable {
    let id = UUID()
    let mine: Bool
    var text: String
    let time = Date()
    var live = false
    var req: Int? = nil
    var failed = false
    /// What the assistant has looked at since its last words, newest last.
    var steps: [ChatStep] = []
    var images: [String] = []
    var pasted: [PastedText] = []
    var action: ActionNote? = nil
}

enum CallState { case pending, answered, cancelled }

final class CallModel: ObservableObject, Identifiable {
    let id = UUID()
    let request: Request
    let arrival = Date()
    var lastAlert: Date
    let fd: Int32
    @Published var state = CallState.pending
    var late: Bool { request.late == true }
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
    /// Long notes opened past their usual height.
    @Published var noteBig: Set<Int> = []
    @Published var noteCue: [Int: Int] = [:]
    @Published var noteJump: [Int: Int] = [:]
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
    var lastChatQ = 0
    var chipTurn = 0
    @Published var oneShots: [String: OneShot] = [:]
    var checkedSig: [Int: String] = [:]
    var labStates: [ObjectIdentifier: AnyObject] = [:]
    /// Labs that have let a response go, by the response they saw.
    @Published var warnings: [SourcedWarning] = []
    /// Warnings the user closed, by question, with the answer they closed them on.
    @Published var waved: [Int: [(answer: String, w: AnswerWarning)]] = [:]
    @Published var cost: Double = 0
    @Published var brief: CallBrief?
    var briefSent = false
    @Published var modelOverride: String?
    var agentCostBase = 0.0
    @Published var ghostDismissed: [Int: String] = [:]
    private var bag = Set<AnyCancellable>()
    private var labsSent = ""
    var respondHandler: ((Response) -> Void)?
    private var draftCounter = 0
    private var debugLog: ((String) -> Void)?

    init(request: Request, fd: Int32) {
        self.request = request
        self.fd = fd
        lastAlert = arrival
        q = Array(repeating: QState(), count: request.questions.count)
        threads = Array(repeating: [], count: request.questions.count)
        $q.debounce(for: .seconds(3), scheduler: RunLoop.main).sink { [weak self] _ in self?.scheduleChecks() }.store(in: &bag)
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
        if let a = agent, a.model != effectiveModel || a.effort != Prefs.effort {
            sessionId = a.sessionId
            a.stop()
            agent = nil
        }
        if agent == nil {
            agent = SideAgent(request: request, callId: id.uuidString, model: effectiveModel, effort: Prefs.effort, resume: sessionId)
            agentCostBase = 0
            agent?.onEvent = { [weak self] r, k, t in self?.handle(r, k, t) }
            if ProcessInfo.processInfo.environment["HUDDLE_DEBUG"] == "1" {
                let path = callDir + "/agent.log"
                agent?.debug = { line in
                    guard let h = FileHandle(forWritingAtPath: path) ?? (FileManager.default.createFile(atPath: path, contents: nil) ? FileHandle(forWritingAtPath: path) : nil) else { return }
                    h.seekToEndOfFile(); h.write(Data((line + "\n").utf8)); try? h.close()
                }
                debugLog = agent?.debug
            }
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
        let labs = Labs.shared.promptBlock
        var labsPart = ""
        if labs != labsSent {
            labsPart = "\n\n" + (labs.isEmpty ? "<huddle_labs>No lab features are on now.</huddle_labs>" : labs)
            labsSent = labs
        }
        if let id = ask(qi, "chat", "[Q\(qi + 1): \(header(qi))] \(body)\n\n" + turnBlock() + labsPart + takeBriefForChat() + labContext(qi), images: paths) {
            threads[qi][threads[qi].count - 1].req = id
        } else {
            fail(qi, "chat", "Could not start the assistant. Is the claude command installed?")
        }
    }

    private func labContext(_ qi: Int) -> String {
        Labs.shared.active.map { $0.chatContext(self, qi) }.filter { !$0.isEmpty }.map { "\n\n" + $0 }.joined()
    }

    private var anyBusy: Bool {
        threads.contains { $0.contains { $0.live } } || !waitingOn.isEmpty || q.contains { $0.drafting && !$0.draftQueued }
    }

    /// A draft waits for a reply that is still being written, so it never shares a turn with the chat.
    func draftNote(_ qi: Int, firm: Bool = false) {
        guard live, !q[qi].drafting, !threads[qi].isEmpty else { return }
        let busy = anyBusy
        q[qi].drafting = true
        q[qi].draftStatus = nil
        q[qi].draftRetried = firm
        if busy { q[qi].draftQueued = true; return }
        startDraft(qi, firm: firm)
    }

    private func startDraft(_ qi: Int, firm: Bool) {
        q[qi].drafting = true
        q[qi].draftQueued = false
        q[qi].draftedAt = threads[qi].count
        draftCounter += 1
        let seq = draftCounter
        q[qi].draftSeq = seq
        let ans = answerText(qi)
        var msg = "[DRAFT NOTE Q\(qi + 1): \(header(qi))] (user's current answer: \(ans.isEmpty ? "none yet" : ans)) Write the note."
        if firm { msg += " The user pressed Draft, so a note is wanted: do not answer NONE. Pass on the latest recommendation and caveats from the discussion in the user's voice." }
        if ask(qi, "note", msg) == nil {
            fail(qi, "note", "Could not start the assistant.")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) { [weak self] in
            guard let self, self.q[qi].drafting, self.q[qi].draftSeq == seq else { return }
            self.q[qi].drafting = false
            self.q[qi].draftStatus = "Drafting took too long."
            self.noteOpen.insert(qi)
        }
    }

    private func runQueuedDrafts() {
        guard !anyBusy, let qi = q.indices.first(where: { q[$0].draftQueued }) else { return }
        startDraft(qi, firm: q[qi].draftRetried)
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

    /// The user asked to write the note: open it, bring it into view and put the caret in it.
    func openNote(_ qi: Int) {
        withAnimation(Motion.quick) { _ = noteOpen.insert(qi) }
        noteJump[qi, default: 0] += 1
        focusField("q\(qi).note")
    }

    func noteTyped(_ qi: Int) { q[qi].noteEdited = true; q[qi].drafted = false }

    private func fail(_ qi: Int, _ kind: String, _ text: String, req: Int? = nil) {
        if kind == "chat", let i = req.flatMap({ bubbleIndex(qi, $0, create: false) }) ?? threads[qi].lastIndex(where: { $0.live }) {
            threads[qi][i].text = text; threads[qi][i].live = false; threads[qi][i].failed = true
        } else if kind == "note" {
            q[qi].draftStatus = text
            noteOpen.insert(qi)
        } else {
            flash = text
        }
        q[qi].drafting = false
        q[qi].draftQueued = false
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

    func handle(_ r: Int, _ kind: SideAgent.Kind, _ text: String) {
        if kind == .cost { noteCost(Double(text) ?? 0); return }
        guard let (qi, rk) = target(r) else { return }
        if rk == "chat", kind == .done || kind == .split || kind == .error, drainFirst(r, kind, text) { return }
        if kind == .error { waitingOn[qi] = nil }
        switch (rk, kind) {
        case ("chat", .delta):
            if let i = bubbleIndex(qi, r, create: false), !threads[qi][i].steps.isEmpty { threads[qi][i].steps = [] }
            streamBuf[r, default: ""] += text
            queueFlush()
        case ("chat", .waiting):
            waitingOn[qi] = text.isEmpty ? nil : text
        case ("chat", .split):
            if let i = bubbleIndex(qi, r, create: false) {
                threads[qi][i].live = false; threads[qi][i].steps = []
                threads[qi].insert(ChatMsg(mine: false, text: "", live: true, req: r), at: i + 1)
            }
            if LayoutState.shared.chatCollapsed { unread += 1 }
        case ("chat", .tool(let id)):
            if let i = bubbleIndex(qi, r, create: r == -1) { threads[qi][i].steps.append(ChatStep(id: id, label: text)) }
        case ("chat", .toolDone(let id)):
            if let i = bubbleIndex(qi, r, create: false), let k = threads[qi][i].steps.lastIndex(where: { $0.id == id }) { threads[qi][i].steps[k].done = true }
        case ("chat", .done):
            reqs[r] = nil
            guard let i = bubbleIndex(qi, r, create: false) else { break }
            if r == -1 && threads[qi][i].text.isEmpty { threads[qi].remove(at: i); break }
            threads[qi][i].live = false; threads[qi][i].steps = []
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
        if rk == "chat", kind == .done || kind == .error || kind == .waiting { runQueuedDrafts() }
        if rk == "chat", kind == .done { scheduleChecks() }
    }

    private func isNone(_ s: String) -> Bool { s.trimmingCharacters(in: CharacterSet(charactersIn: "`.*_ \n")).uppercased() == "NONE" }

    /// The reply without a trailing PICK line, a leading `Note:` label, or a closing NONE line after real text.
    func cleanDraft(_ raw: String) -> String {
        var lines = splitPick(raw, call: self).0.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        while let l = lines.last, l.trimmingCharacters(in: .whitespaces).isEmpty || isNone(l) && lines.count > 1 { lines.removeLast() }
        if let f = lines.first {
            let t = f.trimmingCharacters(in: CharacterSet(charactersIn: "*#_ "))
            if t.lowercased().hasPrefix("note:") { lines[0] = String(t.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func fallbackNote(_ qi: Int) -> String? {
        for m in threads[qi].reversed() where !m.mine && !m.failed && !m.live && m.action == nil {
            if let n = noteSection(splitPick(m.text, call: self).0) { return n }
        }
        return nil
    }

    private func finishDraft(_ r: Int, _ qi: Int, _ kind: String) {
        let raw = buffers[r] ?? ""
        buffers[r] = nil
        reqs[r] = nil
        debugLog?("finishDraft q\(qi + 1) \(kind) drafting=\(q[qi].drafting) raw=\(raw.debugDescription)")
        guard q[qi].drafting else { return }
        q[qi].drafting = false
        var out = cleanDraft(raw)
        if kind == "reason" {
            if out.isEmpty || isNone(out) { flash = "Nothing in the discussion says what is wrong with the question." } else { q[qi].reason = out }
            runQueuedDrafts()
            return
        }
        if out.isEmpty || isNone(out) {
            if !q[qi].draftRetried {
                q[qi].draftRetried = true
                q[qi].drafting = true
                startDraft(qi, firm: true)
                return
            }
            guard let fb = fallbackNote(qi) else {
                q[qi].draftStatus = "Nothing to pass on from this discussion yet."
                noteOpen.insert(qi)
                runQueuedDrafts()
                return
            }
            out = fb
        }
        q[qi].noteBackup = q[qi].note
        q[qi].note = out
        q[qi].noteEdited = false
        q[qi].drafted = true
        q[qi].draftStatus = nil
        cueNote(qi, "Drafted a note for Q\(qi + 1)")
        runQueuedDrafts()
    }

    func stopAgent() {
        agent?.stop(); agent = nil
        oneShots.values.forEach { $0.cancel() }; oneShots = [:]
    }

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
                threads[k][j].steps = []
                threads[k][j].text += threads[k][j].text.isEmpty ? "(stopped)" : "\n\n(stopped)"
            }
            q[k].drafting = false
            q[k].draftQueued = false
        }
    }

    var sessionName: String { request.title.isEmpty ? URL(fileURLWithPath: request.cwd).lastPathComponent : request.title }
    var repo: String { URL(fileURLWithPath: request.cwd).lastPathComponent }
    var shortId: String { "#" + request.sessionId.prefix(6) }
    var live: Bool { state == .pending }
    var single: Bool { q.count == 1 }
    var advanceTitle: String { single ? "Send answer" : tab + 1 < q.count ? "Next" : "Review" }
    func advance() { if single { respondHandler?(answerResponse()) } else { animate { tab += 1 } } }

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
    var waiting: Int { calls.filter { $0.live && !$0.silenced }.count }

    func add(_ request: Request, fd: Int32) {
        let c = CallModel(request: request, fd: fd)
        c.respondHandler = { [weak self, weak c] r in if let c { self?.respond(c, r) } }
        calls.append(c)
        if selected == nil { selected = c.id }
        onArrival?()
        onChange?()
    }

    /// The `huddle://open` link on Claude Code's dialog: bring the question for that session forward.
    func reveal(session: String?) {
        let match = calls.last { c in !c.state.isFinished && (session == nil || c.request.sessionId == session) }
            ?? calls.last { session == nil || $0.request.sessionId == session }
        if let match { selected = match.id }
    }

    func respond(_ c: CallModel, _ r: Response) {
        guard c.live else { return }
        let r = c.outgoing(r)
        guard var data = try? JSONEncoder().encode(r) else { return }
        data.append(10)
        _ = writeAll(c.fd, data)
        shutdown(c.fd, SHUT_RDWR)
        c.state = .answered
        c.stopAgent()
        remove(c)
    }

    func dismiss(_ c: CallModel) { remove(c) }

    func perform(call: String, name: String, args: [String: Any]) -> (ok: Bool, text: String) {
        guard let c = calls.first(where: { $0.id.uuidString == call }) else { return (false, "Rejected: that question is no longer open.") }
        return c.perform(name, args)
    }

    func remove(_ c: CallModel) {
        let wasSelected = selected == c.id
        calls.removeAll { $0.id == c.id }
        if wasSelected { selected = (ordered.first { $0.live && !$0.silenced } ?? ordered.first { $0.live } ?? ordered.first)?.id }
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
        Labs.shared.active.forEach { $0.tick(self) }
        var nag = false
        for c in calls where c.live && !c.silenced && now.timeIntervalSince(c.lastAlert) >= Self.alertAfter { c.lastAlert = now; nag = true }
        if nag { onNag?() }
    }

    static let alertAfter: TimeInterval = 300
}

extension CallState {
    var isFinished: Bool { self != .pending }
}
