import SwiftUI

func testActivity() {
    let label = SideAgent.toolLabel
    expect(label("Bash", ["command": "git diff", "description": "Read the join controller changes"]) == "Read the join controller changes", "a command shows its description")
    expect(label("Bash", ["command": "git diff\nls"]) == "Running git diff", "a command without one shows its first line")
    expect(label("Read", ["file_path": "/a/b/Agent.swift"]) == "Reading Agent.swift", "a file shows its name")
    expect(label("Agent", ["subagent_type": "advisor", "description": "Check the plan"]) == "Asking advisor: Check the plan", "a helper shows who and why")
    expect(label("mcp__claude_ai_Slack__slack_read_thread", [:]) == "Slack: read thread", "a connector shows its name")
    expect(label("mcp__huddle__set_note", [:]) == "Huddle: set note", "an app control reads as words")

    expect(label("SubagentHandback", [:]) == "Reporting back", "a helper finishing reads as words")

    let store = Store(), (c, _) = openCall(store)
    func last() -> ChatMsg { c.threads[0].last! }
    c.lastChatQ = 0
    c.threads[0] = [ChatMsg(mine: false, text: "", live: true, req: -1)]
    c.handle(-1, .tool("a"), "First")
    c.handle(-1, .tool("b"), "Second")
    c.handle(-1, .toolDone("a"), "")
    expect(last().steps.map(\.done) == [true, false], "steps finish one by one, in any order")
    shot("activity", ChatPane(call: c, i: 0), CGSize(width: 420, height: 420))
    c.handle(-1, .toolDone("b"), "")
    shot("activity-thinking", ChatPane(call: c, i: 0), CGSize(width: 420, height: 420))
    c.handle(-1, .delta, "Let me check.")
    c.handle(-1, .tool("c"), "Third")
    wait(1) { last().text == "Let me check." }
    expect(last().steps.map(\.label) == ["Third"], "words clear the steps before them and keep the ones after")
    shot("activity-text", ChatPane(call: c, i: 0), CGSize(width: 420, height: 420))
    c.handle(-1, .done, "")
    expect(!last().live && last().steps.isEmpty, "a finished reply shows only its words")
}
