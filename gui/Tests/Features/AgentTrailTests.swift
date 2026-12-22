import Foundation

func testAgentTrail() {
    func ev(_ type: String, _ content: Any) -> [String: Any] { ["type": type, "timestamp": "2026-12-01T09:30:00.123Z", "message": ["content": content]] }
    let events = [
        ev("user", "Make the cache faster"),
        ev("assistant", [["type": "text", "text": "I will look at the store first.\nThen more."], ["type": "tool_use", "id": "1", "name": "Read", "input": ["file_path": "/x/store.rb"]]]),
        ev("assistant", [["type": "tool_use", "id": "2", "name": "Bash", "input": ["command": "make test", "description": "Run the tests"]]]),
        ev("user", [["type": "tool_result", "tool_use_id": "2", "is_error": true, "content": "2 failures\nmore"]]),
        ev("assistant", [["type": "tool_use", "id": "3", "name": "Edit", "input": ["file_path": "/x/store.rb"]], ["type": "tool_use", "id": "4", "name": "AskUserQuestion", "input": [:]]]),
    ]
    let s = Trail.read(events)
    expect(s.map(\.text) == ["Make the cache faster", "I will look at the store first.", "Reading store.rb", "Run the tests", "Edited store.rb"], "steps: \(s.map(\.text))")
    expect(s[3].kind == .failed && s[3].detail == "2 failures", "a failed command says why")
    expect(s[0].time != nil, "has times")
    let t = Trail(); t.steps = s
    shot("trail", TrailPanel(st: t), CGSize(width: 520, height: 330))
}
