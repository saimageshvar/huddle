// `huddle-hook mcp --call <id>`: a stdio MCP server the side agent uses to see and drive its Huddle window.
// Every tool call is forwarded over the app's socket; the app applies it and answers with the result.
import Foundation

private func obj(_ props: [String: Any], required: [String] = []) -> [String: Any] {
    ["type": "object", "properties": props, "required": required]
}
private let qProp: [String: Any] = ["type": "integer", "description": "Question number, starting at 1. Defaults to the question this chat is about."]
private let letterList: [String: Any] = ["type": "array", "items": ["type": "string"], "description": "Option numbers as the app shows them (1, 2, ...), or other for Something else."]

private let tools: [[String: Any]] = [
    ["name": "get_state", "description": "Current answers, notes and tab of the question set.", "inputSchema": obj([:])],
    ["name": "select_options", "description": "Pick options on a question by number. Single-select questions take one.",
     "inputSchema": obj(["q": qProp, "options": letterList, "mode": ["type": "string", "enum": ["replace", "add", "remove"], "description": "Multi-select questions: replace, add or remove. On single-select, remove unpicks and anything else replaces."]], required: ["options"])],
    ["name": "set_other", "description": "Write the Something else answer and select it.",
     "inputSchema": obj(["q": qProp, "text": ["type": "string"]], required: ["text"])],
    ["name": "clear_answer", "description": "Clear the picked options and Something else text.", "inputSchema": obj(["q": qProp])],
    ["name": "set_note", "description": "Write, append to, or clear the note for the main agent.",
     "inputSchema": obj(["q": qProp, "text": ["type": "string", "description": "Required unless mode is clear."], "mode": ["type": "string", "enum": ["replace", "append", "clear"]]])],
    ["name": "open_tab", "description": "Show a question tab or the Review tab.",
     "inputSchema": obj(["target": ["type": "string", "description": "A question number like \"2\", or \"review\". Only for navigation the user asked for."]], required: ["target"])],
    ["name": "toggle_preview", "description": "Open or close an option's preview.",
     "inputSchema": obj(["q": qProp, "option": ["type": "string", "description": "Option number as shown."], "open": ["type": "boolean"]], required: ["option"])],
    ["name": "flag_send_back", "description": "Mark a question as wrongly asked, with the reason, or unflag it with flagged false. Stages it only; the user sends it.",
     "inputSchema": obj(["q": qProp, "reason": ["type": "string"], "flagged": ["type": "boolean", "description": "false to unflag."]])],
    ["name": "close_send_back", "description": "Close the send-back sheet without sending.", "inputSchema": obj([:])],
    ["name": "remember_rule", "description": "Offer to save a lasting preference the user stated, applied to future questions. Shows a card; saved only when the user clicks Remember. Only when the Remember my rules lab is on.",
     "inputSchema": obj(["text": ["type": "string", "description": "The rule in the user's words, one line."]], required: ["text"])],
    ["name": "undo_last", "description": "Undo the most recent change made in this chat.", "inputSchema": obj([:])],
    ["name": "propose", "description": "Ask the user to send the answers, dismiss the question, or send it back. Shows a confirmation card (or the send-back sheet); nothing happens until the user clicks. q and reason apply to send_back only.",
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
