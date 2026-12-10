// PreToolUse hook for AskUserQuestion. Foundation only, so it starts in a few ms. Printing nothing leaves
// Claude Code's built-in dialog in charge.
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)
if let cmd = CommandLine.arguments.dropFirst().first, ["setup", "uninstall", "status", "help", "--help", "-h"].contains(cmd) { runCLI(cmd) }
let stdinData = FileHandle.standardInput.readDataToEndOfFile()

func fileText(_ path: String) -> String? { try? String(contentsOfFile: path, encoding: .utf8) }
func exists(_ p: String) -> Bool { FileManager.default.fileExists(atPath: p) }

guard let input = (try? JSONSerialization.jsonObject(with: stdinData)) as? [String: Any],
      input["tool_name"] as? String == "AskUserQuestion" else { exit(0) }
let sid = input["session_id"] as? String ?? ""
let late = input["hook_event_name"] as? String == "PermissionRequest"

func delegateToTUI() -> Never {
    let bin = ProcessInfo.processInfo.environment["HUDDLE_TUI_BIN"] ?? NSHomeDirectory() + "/.local/bin/huddle"
    let p = Process()
    p.executableURL = URL(fileURLWithPath: bin)
    p.arguments = ["hook"]
    let pipe = Pipe()
    p.standardInput = pipe
    do { try p.run() } catch { exit(0) }
    pipe.fileHandleForWriting.write(stdinData)
    try? pipe.fileHandleForWriting.close()
    p.waitUntilExit()
    exit(p.terminationStatus)
}

let ui = (ProcessInfo.processInfo.environment["HUDDLE_UI"] ?? fileText(huddleHome + "/ui") ?? "gui").trimmingCharacters(in: .whitespacesAndNewlines)
if ui == "tui" { late ? exit(0) : delegateToTUI() }

/// dual: the PreToolUse hook steps aside, so Claude Code's dialog opens at once and the PermissionRequest hook offers the same question in Huddle; the first answer wins.
let dual = (ProcessInfo.processInfo.environment["HUDDLE_MODE"] ?? fileText(huddleHome + "/mode") ?? "").trimmingCharacters(in: .whitespacesAndNewlines) == "dual"
if dual && !late { exit(0) }

func stepAside() -> Bool {
    let home = NSHomeDirectory()
    let away = home + "/.claude/away/state"
    if exists(away + "/active.json") || (!sid.isEmpty && exists(away + "/sessions/\(sid).json")) { return true }
    let hap = home + "/.local/state/hap"
    let data = (try? Data(contentsOf: URL(fileURLWithPath: hap + "/sessions/\(sid).json")))
        ?? (try? Data(contentsOf: URL(fileURLWithPath: hap + "/global.json")))
    guard let d = data, let m = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return false }
    return m["mode"] as? String == "full" && (m["dry"] as? Bool) != true
}
if stepAside() { exit(0) }

guard let toolInput = input["tool_input"] as? [String: Any],
      let qData = try? JSONSerialization.data(withJSONObject: toolInput["questions"] ?? []),
      let questions = try? JSONDecoder().decode([Question].self, from: qData), !questions.isEmpty else { exit(0) }

func sessionTitle(_ path: String) -> String {
    guard let text = fileText(path) else { return "" }
    var title = ""
    for line in text.split(separator: "\n") where line.contains("-title") {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { continue }
        if o["type"] as? String == "custom-title", let t = o["customTitle"] as? String, !t.isEmpty { title = t }
        else if o["type"] as? String == "ai-title", let t = o["aiTitle"] as? String, !t.isEmpty { title = t }
    }
    return title
}

/// Reads .git/HEAD instead of running git: spawning a process through Foundation costs tens of ms.
func gitBranch(_ dir: String) -> String {
    var url = URL(fileURLWithPath: dir)
    for _ in 0..<12 {
        let dot = url.appendingPathComponent(".git").path
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: dot, isDirectory: &isDir) {
            var gitDir = dot
            if !isDir.boolValue, let t = fileText(dot), t.hasPrefix("gitdir:") {
                gitDir = String(t.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let head = (fileText(gitDir + "/HEAD") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return head.hasPrefix("ref: refs/heads/") ? String(head.dropFirst(16)) : ""
        }
        let up = url.deletingLastPathComponent()
        if up.path == url.path { break }
        url = up
    }
    return ""
}

let cwd = input["cwd"] as? String ?? ""
let transcript = input["transcript_path"] as? String ?? ""
let request = Request(sessionId: sid, cwd: cwd, transcriptPath: transcript, title: sessionTitle(transcript),
                      branch: gitBranch(cwd), questions: questions,
                      deadline: Int64(Date().timeIntervalSince1970 + holdSeconds - min(20, holdSeconds / 10)), hookPid: getpid(), late: late ? true : nil)

func launchApp() {
    let exe = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
    let app = exe.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    p.arguments = ["-g", app.path, "--args", "--quiet"]
    try? p.run()
}

func connectWithLaunch() -> Int32? {
    if let fd = connectToApp() { return fd }
    launchApp()
    let end = Date().addingTimeInterval(2)
    while Date() < end {
        usleep(50_000)
        if let fd = connectToApp() { return fd }
    }
    return nil
}


func transcriptTail(_ path: String) -> [Substring] {
    guard let h = FileHandle(forReadingAtPath: path) else { return [] }
    defer { try? h.close() }
    let size = (try? h.seekToEnd()) ?? 0
    try? h.seek(toOffset: size > 524_288 ? size - 524_288 : 0)
    return String(decoding: h.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n")
}

/// The id of the newest AskUserQuestion call in the transcript, the one this hook is holding.
func pendingQuestionId(_ lines: [Substring]) -> String? {
    for line in lines.reversed() where line.contains("\"AskUserQuestion\"") {
        guard let o = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any],
              let content = (o["message"] as? [String: Any])?["content"] as? [[String: Any]] else { continue }
        if let use = content.last(where: { $0["type"] as? String == "tool_use" && $0["name"] as? String == "AskUserQuestion" }) { return use["id"] as? String }
    }
    return nil
}

/// Claude Code does not stop this hook when the question is answered in its own dialog, so the transcript is the signal: once the call has a result, close the socket (Huddle drops the row) and leave.
func watchForNativeAnswer(_ fd: Int32, _ path: String) {
    guard !path.isEmpty else { return }
    Thread.detachNewThread {
        var id: String?
        while true {
            sleep(1)
            let lines = transcriptTail(path)
            if id == nil {
                if let found = pendingQuestionId(lines), !lines.contains(where: { $0.contains("\"tool_use_id\":\"\(found)\"") }) { id = found }
                continue
            }
            if lines.contains(where: { $0.contains("\"tool_use_id\":\"\(id!)\"") }) {
                shutdown(fd, SHUT_RDWR)
                exit(0)
            }
        }
    }
}

guard let fd = connectWithLaunch(),
      var line = try? JSONEncoder().encode(request) else { exit(0) }
line.append(10)
guard writeAll(fd, line) else { exit(0) }
if late { watchForNativeAnswer(fd, transcript) }
guard let reply = readLine(fd),
      let resp = try? JSONDecoder().decode(Response.self, from: reply) else { exit(0) }

var out: [String: Any] = ["hookEventName": late ? "PermissionRequest" : "PreToolUse"]
switch resp.kind {
case "reframe":
    let why = "The user sent this question back instead of answering it:\n\n" + (resp.reason ?? "")
    if late { out["decision"] = ["behavior": "deny", "message": why] } else { out["permissionDecision"] = "deny"; out["permissionDecisionReason"] = why }
case "dismiss":
    let why = "The user dismissed this question to talk first. Do not ask it again or continue the task; stop and wait for their next message."
    if late { out["decision"] = ["behavior": "deny", "message": why, "interrupt": true] } else { out["permissionDecision"] = "deny"; out["permissionDecisionReason"] = why }
case "answer":
    var updated = toolInput
    updated["answers"] = resp.answers ?? [:]
    if let a = resp.annotations, !a.isEmpty { updated["annotations"] = a }
    if late { out["decision"] = ["behavior": "allow", "updatedInput": updated] } else { out["permissionDecision"] = "allow"; out["updatedInput"] = updated }
default:
    exit(0)
}
if let data = try? JSONSerialization.data(withJSONObject: ["hookSpecificOutput": out]) {
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write(Data("\n".utf8))
}
