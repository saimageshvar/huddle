import Foundation
import Darwin

struct Prefs {
    static let models: [(id: String, name: String, note: String)] = [
        ("opus", "Opus", "Deepest reasoning. Slowest."),
        ("sonnet", "Sonnet", "Balanced. Good default."),
        ("haiku", "Haiku", "Fastest. Fine for simple questions."),
    ]
    static let efforts = ["low", "medium", "high", "max"]
    static var model: String {
        get { UserDefaults.standard.string(forKey: "model") ?? "sonnet" }
        set { UserDefaults.standard.set(newValue, forKey: "model") }
    }
    static var effort: String {
        get { UserDefaults.standard.string(forKey: "effort") ?? "medium" }
        set { UserDefaults.standard.set(newValue, forKey: "effort") }
    }
    static func modelName(_ id: String) -> String { models.first { $0.id == id }?.name ?? id }
}

/// The app is often launched by `open`, which gives it a minimal PATH, so look for claude where it is installed.
let claudePath: String? = {
    let home = NSHomeDirectory()
    for p in [home + "/.local/bin/claude", home + "/.claude/local/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
    where FileManager.default.isExecutableFile(atPath: p) { return p }
    let sh = Process()
    sh.executableURL = URL(fileURLWithPath: "/bin/zsh")
    sh.arguments = ["-lc", "command -v claude"]
    let pipe = Pipe()
    sh.standardOutput = pipe
    sh.standardError = FileHandle.nullDevice
    guard (try? sh.run()) != nil else { return nil }
    let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    sh.waitUntilExit()
    let line = out.split(separator: "\n").last.map(String.init) ?? ""
    return FileManager.default.isExecutableFile(atPath: line) ? line : nil
}()

/// The questions with their options and previews, as the assistant reads them.
func questionsBlock(_ req: Request) -> String {
    var qs = ""
    for (i, q) in req.questions.enumerated() {
        let h = (q.header ?? "").isEmpty ? "Question \(i + 1)" : q.header!
        qs += "Q\(i + 1) [\(h)] (\(q.multiSelect == true ? "multi-select" : "single-select")): \(q.question)\n"
        for (j, o) in q.options.enumerated() {
            qs += "   \(j + 1)) \(o.label)" + ((o.description ?? "").isEmpty ? "" : " - \(o.description!)") + "\n"
            if let pv = o.preview, !pv.isEmpty {
                qs += "      Preview shown to the user for option \(j + 1):\n" + pv.split(separator: "\n", omittingEmptySubsequences: false).map { "      | " + $0 }.joined(separator: "\n") + "\n"
            }
        }
    }
    return qs
}

func agentPrompt(_ req: Request) -> String {
    let qs = questionsBlock(req)
    let core = promptResource("side").replacingOccurrences(of: "{{CWD}}", with: req.cwd).replacingOccurrences(of: "{{TRANSCRIPT}}", with: req.transcriptPath)
    let tools = hookBinary == nil ? "" : "\n\n" + promptResource("gui-tools").trimmingCharacters(in: .whitespacesAndNewlines)
    return core.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n" + promptResource("questions").replacingOccurrences(of: "{{QUESTIONS}}", with: qs) + tools
}

/// The helper that also serves the side agent's app-control tools over MCP.
let hookBinary: String? = {
    guard let dir = Bundle.main.executableURL?.deletingLastPathComponent() else { return nil }
    let p = dir.appendingPathComponent("huddle-hook").path
    return FileManager.default.isExecutableFile(atPath: p) ? p : nil
}()

/// The prompt text is shared with the terminal version and /side: build.sh copies prompt/*.md into the app bundle.
func promptResource(_ name: String) -> String {
    guard let url = Bundle.main.url(forResource: name, withExtension: "md"), let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
    return text
}

/// A headless `claude -p` over stream-json, one per question call, started on first use. It runs in its own
/// process group so stopping it also takes down anything it spawned.
final class SideAgent {
    enum Kind: Equatable { case delta, split, tool(String), toolDone(String), waiting, done, error, cost }
    let model: String
    let effort: String
    private(set) var sessionId: String
    private var pid: pid_t = 0
    private var stdinFd: Int32 = -1
    private var queue: [Int] = []
    private var commands: [String: Int] = [:]
    private var active = -1
    private var lifecycleSeen = false
    private let lock = NSLock()
    var onEvent: ((Int, Kind, String) -> Void)?
    var debug: ((String) -> Void)?

    init?(request: Request, callId: String, model: String, effort: String, resume: String) {
        guard let exe = claudePath else { return nil }
        self.model = model
        self.effort = effort
        sessionId = resume
        var args = ["-p", "--name", "huddle [Hdl]", "--model", model, "--effort", effort,
                    "--input-format", "stream-json", "--output-format", "stream-json",
                    "--verbose", "--include-partial-messages", "--replay-user-messages",
                    "--permission-mode", "bypassPermissions",
                    "--append-system-prompt", agentPrompt(request)]
        if !request.transcriptPath.isEmpty { args += ["--add-dir", (request.transcriptPath as NSString).deletingLastPathComponent] }
        if !resume.isEmpty { args += ["--resume", resume] }
        if let hook = hookBinary {
            let cfg: [String: Any] = ["mcpServers": ["huddle": ["command": hook, "args": ["mcp", "--call", callId]]]]
            if let d = try? JSONSerialization.data(withJSONObject: cfg) { args += ["--mcp-config", String(decoding: d, as: UTF8.self)] }
        }

        var inP: [Int32] = [0, 0], outP: [Int32] = [0, 0]
        guard pipe(&inP) == 0, pipe(&outP) == 0 else { return nil }
        var fa: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fa)
        posix_spawn_file_actions_adddup2(&fa, inP[0], 0)
        posix_spawn_file_actions_adddup2(&fa, outP[1], 1)
        posix_spawn_file_actions_addopen(&fa, 2, "/dev/null", O_WRONLY, 0)
        for fd in inP + outP { posix_spawn_file_actions_addclose(&fa, fd) }
        if !request.cwd.isEmpty { posix_spawn_file_actions_addchdir_np(&fa, request.cwd) }
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP))
        posix_spawnattr_setpgroup(&attr, 0)

        var env = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        env["PATH"] = [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
        let argv = ([exe] + args).map { strdup($0) } + [nil]
        let envp = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
        var child: pid_t = 0
        let rc = posix_spawn(&child, exe, &fa, &attr, argv, envp)
        argv.forEach { free($0) }
        envp.forEach { free($0) }
        posix_spawn_file_actions_destroy(&fa)
        posix_spawnattr_destroy(&attr)
        close(inP[0]); close(outP[1])
        guard rc == 0 else { close(inP[1]); close(outP[0]); return nil }
        pid = child
        stdinFd = inP[1]
        let outFd = outP[0]
        Thread.detachNewThread { [weak self] in self?.read(outFd) }
    }

    func send(_ req: Int, _ text: String, images: [String] = []) {
        let uuid = UUID().uuidString.lowercased()
        lock.lock(); queue.append(req); commands[uuid] = req; lock.unlock()
        var content: Any = text
        if !images.isEmpty {
            var blocks: [[String: Any]] = [["type": "text", "text": text]]
            for p in images {
                if let d = try? Data(contentsOf: URL(fileURLWithPath: p)) {
                    blocks.append(["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": d.base64EncodedString()]])
                }
            }
            content = blocks
        }
        let msg: [String: Any] = ["type": "user", "uuid": uuid, "message": ["role": "user", "content": content]]
        guard var data = try? JSONSerialization.data(withJSONObject: msg) else { return }
        data.append(10)
        if !writeAll(stdinFd, data) { emit(req, .error, "Could not reach the assistant.") }
    }

    func stop() {
        if stdinFd >= 0 { close(stdinFd); stdinFd = -1 }
        if pid > 0 { kill(-pid, SIGKILL) }
    }

    private func emit(_ req: Int, _ kind: Kind, _ text: String) {
        DispatchQueue.main.async { [weak self] in self?.onEvent?(req, kind, text) }
    }

    /// The request whose turn is running: the CLI reports when each message starts and completes, so a reply never lands on a message sent later.
    private func head() -> Int {
        lock.lock(); defer { lock.unlock() }
        return lifecycleSeen ? active : (queue.first ?? -1)
    }

    private func read(_ fd: Int32) {
        var buf = Data()
        var chunk = [UInt8](repeating: 0, count: 65536)
        var textSeen = false
        var openAgents: [String: String] = [:]
        var backgroundAgents = Set<String>()
        var waitingShown = false
        while true {
            let n = Darwin.read(fd, &chunk, chunk.count)
            if n <= 0 { break }
            buf.append(contentsOf: chunk[0..<n])
            while let nl = buf.firstIndex(of: 10) {
                let line = buf.subdata(in: buf.startIndex..<nl)
                buf.removeSubrange(buf.startIndex...nl)
                guard let e = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
                let req = head()
                if debug != nil, ["command_lifecycle", "result"].contains(e["type"] as? String ?? "") { debug?("req=\(req) " + String(decoding: line, as: UTF8.self)) }
                let kindOfEvent = e["type"] as? String
                if req == -1, waitingShown, kindOfEvent == "stream_event" || kindOfEvent == "assistant" {
                    waitingShown = false
                    openAgents = [:]
                    backgroundAgents = []
                    emit(-1, .waiting, "")
                }
                switch kindOfEvent {
                case "command_lifecycle":
                    lock.lock()
                    lifecycleSeen = true
                    let id = e["command_uuid"] as? String ?? ""
                    switch e["state"] as? String {
                    case "started": active = commands[id] ?? -1
                    case "completed", "cancelled":
                        let dropped = e["state"] as? String == "cancelled" ? commands[id] : nil
                        if let r = commands[id] { queue.removeAll { $0 == r } }
                        commands[id] = nil
                        if commands.values.contains(active) == false { active = -1 }
                        if let r = dropped { emit(r, .error, "The assistant dropped that message. Try again.") }
                    default: break
                    }
                    lock.unlock()
                case "system":
                    if let s = e["session_id"] as? String, !s.isEmpty { sessionId = s }
                case "stream_event":
                    guard let ev = e["event"] as? [String: Any] else { break }
                    let t = ev["type"] as? String
                    if t == "content_block_start", (ev["content_block"] as? [String: Any])?["type"] as? String == "text", textSeen {
                        emit(req, .split, "")
                    }
                    if t == "content_block_delta", let d = ev["delta"] as? [String: Any], d["type"] as? String == "text_delta" {
                        textSeen = true
                        emit(req, .delta, d["text"] as? String ?? "")
                    }
                case "assistant":
                    let content = (e["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
                    let helper = (e["parent_tool_use_id"] as? String).map { openAgents[$0] ?? "Helper" }
                    for c in content where c["type"] as? String == "tool_use" {
                        if ["Agent", "Task"].contains(c["name"] as? String ?? ""), let id = c["id"] as? String {
                            let input = c["input"] as? [String: Any] ?? [:]
                            openAgents[id] = input["subagent_type"] as? String ?? "a helper agent"
                            if input["run_in_background"] as? Bool == true { backgroundAgents.insert(id) }
                        }
                        let label = SideAgent.toolLabel(c["name"] as? String ?? "", c["input"] as? [String: Any] ?? [:])
                        emit(req, .tool(c["id"] as? String ?? ""), helper.map { "\($0): \(label)" } ?? label)
                    }
                case "user":
                    let content = (e["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
                    for c in content where c["type"] as? String == "tool_result" {
                        guard let id = c["tool_use_id"] as? String else { continue }
                        if !backgroundAgents.contains(id) { openAgents[id] = nil }
                        emit(req, .toolDone(id), "")
                    }
                case "result":
                    lock.lock(); if !lifecycleSeen, !queue.isEmpty { queue.removeFirst() }; lock.unlock()
                    textSeen = false
                    if let c = e["total_cost_usd"] as? Double { emit(req, .cost, String(c)) }
                    if e["is_error"] as? Bool == true { emit(req, .error, e["result"] as? String ?? "Error") } else { emit(req, .done, "") }
                    if let who = openAgents.values.first, e["is_error"] as? Bool != true {
                        waitingShown = true
                        emit(-1, .waiting, who)
                    }
                default: break
                }
            }
        }
        lock.lock(); let pending = queue; queue = []; lock.unlock()
        for r in pending { emit(r, .error, "The assistant stopped unexpectedly.") }
        close(fd)
        var st: Int32 = 0
        waitpid(pid, &st, 0)
    }

    static func toolLabel(_ name: String, _ input: [String: Any]) -> String {
        func text(_ k: String) -> String? {
            let v = (input[k] as? String ?? "").split(whereSeparator: \.isNewline).first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            return v.isEmpty ? nil : String(v.prefix(120))
        }
        switch name {
        case "Bash": return text("description") ?? text("command").map { "Running \($0)" } ?? "Running a command"
        case "Agent", "Task": return "Asking \(text("subagent_type") ?? "a helper agent")" + (text("description").map { ": \($0)" } ?? "")
        case "ToolSearch": return "Finding the right tool"
        case "SubagentHandback": return "Reporting back"
        case "WebSearch": return text("query").map { "Searching the web for \($0)" } ?? "Searching the web"
        case "WebFetch": return "Reading \(text("url").flatMap { URL(string: $0)?.host } ?? "a web page")"
        case "Skill": return "Using the \(text("skill") ?? "") skill".replacingOccurrences(of: "  ", with: " ")
        default: break
        }
        if name.hasPrefix("mcp__") {
            let parts = name.dropFirst(5).components(separatedBy: "__")
            let server = parts[0].replacingOccurrences(of: "claude_ai_", with: "")
            var tool = parts.dropFirst().joined(separator: " ")
            if tool.lowercased().hasPrefix(server.lowercased() + "_") { tool = String(tool.dropFirst(server.count + 1)) }
            return "\(server.prefix(1).uppercased() + server.dropFirst()): \(tool)".replacingOccurrences(of: "_", with: " ")
        }
        for k in ["file_path", "pattern", "path"] {
            guard var v = input[k] as? String, !v.isEmpty else { continue }
            v = v.contains("/.claude/projects/") ? "the main conversation" : (v as NSString).lastPathComponent
            let verb = ["Read": "Reading", "Grep": "Searching for", "Glob": "Looking for"][name] ?? name
            return "\(verb) \(v)"
        }
        return name
    }

    /// Kills side agents orphaned by a Huddle that died without cleaning up (parent pid 1).
    static func reapStale() {
        let out = run("/usr/bin/pgrep", ["-f", "claude.*--name huddle \\[Hdl\\]"])
        for f in out.split(separator: "\n") {
            guard let p = pid_t(f) else { continue }
            if run("/bin/ps", ["-o", "ppid=", "-p", String(p)]).trimmingCharacters(in: .whitespacesAndNewlines) == "1" {
                kill(-p, SIGKILL); kill(p, SIGKILL)
            }
        }
    }

    private static func run(_ exe: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let d = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: d, as: UTF8.self)
    }
}
