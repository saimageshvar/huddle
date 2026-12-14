// `huddle-hook mcp --call <id>`: a stdio MCP server the side agent uses to see and drive its Huddle window.
// Every tool call is forwarded over the app's socket; the app applies it and answers with the result.
import Foundation

private func obj(_ props: [String: Any], required: [String] = []) -> [String: Any] {
    ["type": "object", "properties": props, "required": required]
}
private let qProp: [String: Any] = ["type": "integer", "description": "Question number, starting at 1. Defaults to the question on screen."]
private let letterList: [String: Any] = ["type": "array", "items": ["type": "string"], "description": "Option letters such as a, b, or other for Something else."]

private let tools: [[String: Any]] = [
    ["name": "get_state", "description": "Current answers, notes and tab of the question set.", "inputSchema": obj([:])],
    ["name": "select_options", "description": "Pick option letters on a question. Single-select questions take one letter.",
     "inputSchema": obj(["q": qProp, "letters": letterList, "mode": ["type": "string", "enum": ["replace", "add", "remove"]]], required: ["letters"])],
    ["name": "set_other", "description": "Write the Something else answer and select it.",
     "inputSchema": obj(["q": qProp, "text": ["type": "string"]], required: ["text"])],
    ["name": "clear_answer", "description": "Clear the picked options and Something else text.", "inputSchema": obj(["q": qProp])],
    ["name": "set_note", "description": "Write or append to the note for the main agent. Text must not be empty.",
     "inputSchema": obj(["q": qProp, "text": ["type": "string", "minLength": 1], "mode": ["type": "string", "enum": ["replace", "append"]]], required: ["text"])],
    ["name": "open_tab", "description": "Show a question tab or the Review tab.",
     "inputSchema": obj(["target": ["type": "string", "description": "A question number like \"2\", or \"review\"."]], required: ["target"])],
    ["name": "toggle_preview", "description": "Open or close an option's preview.",
     "inputSchema": obj(["q": qProp, "letter": ["type": "string"], "open": ["type": "boolean"]], required: ["letter"])],
    ["name": "flag_send_back", "description": "Mark a question as wrongly asked, with the reason. Stages it only; the user sends it.",
     "inputSchema": obj(["q": qProp, "reason": ["type": "string"]], required: ["reason"])],
    ["name": "run_command", "description": "Run an in-app command: draft_note drafts the note from the discussion, draft_reason drafts why the question is wrong.",
     "inputSchema": obj(["q": qProp, "name": ["type": "string", "enum": ["draft_note", "draft_reason"]]], required: ["name"])],
    ["name": "propose", "description": "Ask the user to send the answers, dismiss the question, or send it back. Shows a confirmation card (or the send-back sheet); nothing happens until the user clicks.",
     "inputSchema": obj(["kind": ["type": "string", "enum": ["send_answers", "dismiss", "send_back"]], "q": qProp, "reason": ["type": "string"]], required: ["kind"])],
]

private func forward(_ call: String, _ name: String, _ args: [String: Any]) -> (Bool, String) {
    guard let fd = connectToApp() else { return (false, "Huddle is not running.") }
    defer { close(fd) }
    guard var d = try? JSONSerialization.data(withJSONObject: ["type": "action", "call": call, "name": name, "args": args]) else { return (false, "Bad request.") }
    d.append(10)
    guard writeAll(fd, d), let line = readLine(fd), let r = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return (false, "Huddle did not answer.") }
    return (r["ok"] as? Bool ?? false, r["text"] as? String ?? "")
}

private func send(_ o: [String: Any]) {
    guard var d = try? JSONSerialization.data(withJSONObject: o) else { return }
    d.append(10)
    FileHandle.standardOutput.write(d)
}

func runMcp() -> Never {
    let a = CommandLine.arguments
    let call = a.firstIndex(of: "--call").flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } ?? ""
    while let line = readLine(strippingNewline: true) {
        guard let m = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], let method = m["method"] as? String else { continue }
        guard let id = m["id"] else { continue }
        let params = m["params"] as? [String: Any] ?? [:]
        switch method {
        case "initialize":
            send(["jsonrpc": "2.0", "id": id, "result": ["protocolVersion": params["protocolVersion"] as? String ?? "2024-11-05",
                                                         "capabilities": ["tools": [String: Any]()], "serverInfo": ["name": "huddle", "version": "1"]]])
        case "tools/list":
            send(["jsonrpc": "2.0", "id": id, "result": ["tools": tools]])
        case "tools/call":
            let (ok, text) = forward(call, params["name"] as? String ?? "", params["arguments"] as? [String: Any] ?? [:])
            send(["jsonrpc": "2.0", "id": id, "result": ["content": [["type": "text", "text": text]], "isError": !ok]])
        case "ping":
            send(["jsonrpc": "2.0", "id": id, "result": [String: Any]()])
        default:
            send(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": "Method not found"]])
        }
    }
    exit(0)
}
