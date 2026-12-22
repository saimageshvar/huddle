import Foundation

func testWhatChanged() {
    let dir = huddleHome + "/repo"
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    func git(_ a: String...) { _ = runLocalNow("/usr/bin/git", ["-c", "user.name=t", "-c", "user.email=t@t"] + a, cwd: dir) }
    git("init", "-q")
    try? "one\ntwo\n".write(toFile: dir + "/a.txt", atomically: true, encoding: .utf8)
    try? "x\n".write(toFile: dir + "/b.txt", atomically: true, encoding: .utf8)
    git("add", "."); git("commit", "-qm", "first")
    try? "one\n2\nthree\n".write(toFile: dir + "/a.txt", atomically: true, encoding: .utf8)
    try? "y\n".write(toFile: dir + "/b.txt", atomically: true, encoding: .utf8)
    try? "new\n".write(toFile: dir + "/c.txt", atomically: true, encoding: .utf8)
    let t = huddleHome + "/t.jsonl"
    let e: [String: Any] = ["type": "assistant", "message": ["content": [["type": "tool_use", "name": "Edit", "input": ["file_path": (dir as NSString).resolvingSymlinksInPath + "/b.txt"]]]]]
    try? JSONSerialization.data(withJSONObject: e).write(to: URL(fileURLWithPath: t))

    turnOn("WhatChanged")
    let store = Store()
    let (c, _) = openCall(store, makeRequest(cwd: dir, transcript: t))
    let st = c.lab(Changes.self)
    st.load(c)
    wait(5) { st.files != nil }
    let f = st.files ?? []
    expect(f.map(\.path) == ["b.txt", "a.txt", "c.txt"], "the session's file is first: \(f.map(\.path))")
    expect(f.first { $0.path == "a.txt" }.map { $0.added == 2 && $0.removed == 1 } == true, "counts lines")
    expect(f.last?.untracked == true && f.last?.patch.contains("+new") == true, "shows a new file")
    expect(Changes.read("/", touched: []) == nil, "a folder outside git says so")
    st.selected = "a.txt"
    shot("changes", ChangesPanel(st: st), CGSize(width: 820, height: 420))
}
