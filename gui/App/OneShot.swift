import Foundation

/// A short `claude -p` run outside the chat session for background checks: no MCP servers, no saved session,
/// structured output. It never touches the chat's history, so a check that finds nothing leaves no trace.
final class OneShot {
    struct Output { var data: [String: Any]?; var cost: Double; var error: String? }
    private let proc = Process()
    #if TESTING
    /// Stands in for the model in tests.
    static var fake: ((String) -> [String: Any]?)?
    #endif

    @discardableResult
    static func run(_ prompt: String, schema: [String: Any], cwd: String, readDirs: [String]? = nil, model: String = "haiku",
                    done: @escaping (Output) -> Void) -> OneShot? {
        #if TESTING
        if let f = fake {
            let data = f(prompt)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { done(Output(data: data, cost: 0.001, error: data == nil ? "No answer" : nil)) }
            return OneShot()
        }
        #endif
        guard let exe = claudePath, let sd = try? JSONSerialization.data(withJSONObject: schema) else { return nil }
        let o = OneShot()
        var args = ["-p", "--name", "huddle [Hdl]", "--model", model, "--strict-mcp-config", "--no-session-persistence",
                    "--disable-slash-commands", "--output-format", "json", "--json-schema", String(decoding: sd, as: UTF8.self)]
        if let dirs = readDirs {
            args += ["--tools", "Read,Grep,Glob", "--permission-mode", "bypassPermissions"]
            for d in dirs where !d.isEmpty { args += ["--add-dir", d] }
        } else {
            args += ["--tools", ""]
        }
        o.proc.executableURL = URL(fileURLWithPath: exe)
        o.proc.arguments = args
        if !cwd.isEmpty, FileManager.default.fileExists(atPath: cwd) { o.proc.currentDirectoryURL = URL(fileURLWithPath: cwd) }
        var env = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        env["PATH"] = [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", env["PATH"] ?? "/usr/bin:/bin"].joined(separator: ":")
        o.proc.environment = env
        let input = Pipe(), output = Pipe()
        o.proc.standardInput = input
        o.proc.standardOutput = output
        o.proc.standardError = FileHandle.nullDevice
        do { try o.proc.run() } catch { return nil }
        DispatchQueue.global().async {
            input.fileHandleForWriting.write(Data(prompt.utf8))
            try? input.fileHandleForWriting.close()
            let d = output.fileHandleForReading.readDataToEndOfFile()
            o.proc.waitUntilExit()
            let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
            let out = Output(data: j?["structured_output"] as? [String: Any], cost: j?["total_cost_usd"] as? Double ?? 0,
                             error: j == nil ? "The check did not finish." : (j?["is_error"] as? Bool == true ? j?["result"] as? String ?? "Error" : nil))
            DispatchQueue.main.async { if o.proc.terminationReason != .uncaughtSignal { done(out) } }
        }
        return o
    }

    func cancel() { if proc.isRunning { proc.terminate() } }
}

extension CallModel {
    /// What a background check reads: the questions, the live state and the chat about one question (newest part when long).
    func checkContext(_ qi: Int?) -> String {
        var s = "The main agent's working directory: \(request.cwd)\nIts transcript (JSONL, newest last; Grep it, never read it whole): \(request.transcriptPath)\n\nQuestions:\n" + questionsBlock(request) + "\n" + stateText()
        for k in q.indices where qi == nil || qi == k {
            let t = threads[k].filter { $0.action == nil && !$0.text.isEmpty }.map { ($0.mine ? "User: " : "Assistant: ") + $0.text }.joined(separator: "\n\n")
            if !t.isEmpty { s += "\n\nChat about Q\(k + 1):\n" + String(t.suffix(6000)) }
        }
        return s
    }
}
