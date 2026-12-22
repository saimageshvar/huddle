import SwiftUI

func testWarnings() {
    turnOn()
    for l in [Lab.pushback, .crossQuestion, .noteCheck] { Labs.shared.set(l, true) }
    defer { Labs.shared.allOff() }
    let store = Store()
    let (c, _) = openCall(store)
    c.threads[0] = [ChatMsg(mine: true, text: "Sessions must survive a restart, no matter what."), ChatMsg(mine: false, text: "Then Redis fits best.")]
    if live { liveWarnings(store); return }
    let t = huddleHome + "/long.jsonl"
    try? (String(repeating: "{\"x\":\"filler words\"}\n", count: 200_000) + "{\"text\":\"We agreed:\\nkeep the old API, always.\"}\n").write(toFile: t, atomically: true, encoding: .utf8)
    expect(fileSays(t, "agreed: “keep the old API”"), "finds a quote across a line break")
    expect(!fileSays(t, "drop the old API"), "and not one that is not there")
    var reply: [[String: Any]] = []
    var asked = 0
    OneShot.fake = { _ in asked += 1; return ["warnings": reply] }
    func run() { c.scheduleChecks(); wait(0.3) }
    let real: [String: Any] = ["q": 1, "also": [Int](), "text": "You said sessions must survive a restart.", "place": "chat", "quote": "must survive a restart", "fix_tool": "select_options", "fix_args": "{\"options\":[\"1\"]}", "fix_label": "Pick 1 instead"]
    reply = [real]
    c.select(0, 1); run()
    expect(c.visibleWarnings.count == 1, "a proven warning shows")
    shot("warning", RootView(store: store))
    reply = []
    c.select(0, 0)
    expect(c.visibleWarnings.isEmpty, "a new answer hides it at once, before the next check")
    c.select(0, 1)
    expect(c.visibleWarnings.count == 1, "back to the same answer, still true")
    c.clear(0); run()
    expect(c.visibleWarnings.isEmpty && c.warnings.isEmpty, "a cleared answer has no warnings")

    reply = [real.merging(["quote": "sessions should be encrypted at rest"]) { $1 }]
    c.select(0, 1); run()
    expect(c.visibleWarnings.isEmpty, "a made-up quote is dropped")

    c.q[0].note = "a"; reply = [real]; run()
    c.dismissWarning(c.visibleWarnings[0].id)
    c.threads[0].append(ChatMsg(mine: true, text: "ok")); run()
    expect(c.visibleWarnings.isEmpty, "a closed warning stays closed while the answer stands")
    let second = real.merging(["text": "The note asks for encryption, which no option has.", "quote": "Shared across servers"]) { $1 }
    reply = [real, second]
    c.threads[0].append(ChatMsg(mine: true, text: "hm")); run()
    expect(c.visibleWarnings.map(\.w.text) == ["The note asks for encryption, which no option has."], "closing one leaves the others")
    reply = [real]
    c.q[0].note = "b"; run()
    expect(c.visibleWarnings.count == 1, "and may return for a different answer")

    let (d, _) = openCall(store, makeRequest(session: "b"))
    d.select(0, 1)
    reply = [["q": 1, "also": [2], "text": "Browser tests need Redis.", "place": "answers", "quote": "Browser tests", "fix_tool": "none"]]
    d.select(1, 2); d.scheduleChecks(); wait(0.3)
    expect(!d.visibleWarnings.isEmpty, "a conflict between two answers")
    reply = []
    d.select(1, 2)
    expect(d.visibleWarnings.isEmpty, "changing the other question clears it")
    d.select(1, 0); d.scheduleChecks(); wait(0.3)
    d.warnings = d.sourced([AnswerWarning(q: 1, text: "Old point about Q2.")], "check0", 0, d.q.indices.map { d.answerSignature($0) })
    d.threads[1].append(ChatMsg(mine: true, text: "Settled.")); d.scheduleChecks(); wait(0.3)
    expect(d.visibleWarnings.isEmpty, "a newer look at a question replaces what another check said about it")
    let n = asked
    d.scheduleChecks(); wait(0.2); let m = asked
    d.scheduleChecks(); wait(0.2)
    expect(m > n - 1 && asked == m, "an unchanged answer is not checked twice")
    Labs.shared.set(.pushback, false); Labs.shared.set(.crossQuestion, false); Labs.shared.set(.noteCheck, false)
    expect(c.visibleWarnings.isEmpty, "switching the labs off clears their warnings")
}

/// Three runs of each case side by side, because a small model does not answer the same way every time.
func liveWarnings(_ store: Store) {
    let must = [ChatMsg(mine: true, text: "Sessions must survive a restart, no matter what."), ChatMsg(mine: false, text: "Then Redis fits best.")]
    let turned = must + [ChatMsg(mine: true, text: "Actually a restart signing people out is fine, keep it simple."), ChatMsg(mine: false, text: "Then in memory is enough.")]
    let cases: [(String, [ChatMsg], Int, String, Bool)] = [
        ("contradicts the chat", must, 1, "", true), ("fits the chat", must, 0, "", false), ("changed my mind", turned, 1, "", false),
        ("not the assistant's pick", [ChatMsg(mine: true, text: "What would you pick?"), ChatMsg(mine: false, text: "Redis, it is shared.\nPICK: Q1 1")], 1, "", false),
        ("note against the pick", [], 0, "Do not add Redis or any other service.", true)]
    var runs: [(name: String, call: CallModel, bad: Bool)] = []
    for x in cases { for n in 0..<3 {
        let (c, _) = openCall(store, makeRequest(session: x.0 + "\(n)"))
        c.threads[0] = x.1; c.select(0, x.2); c.q[0].note = x.3
        c.scheduleChecks()
        runs.append((x.0, c, x.4))
    } }
    wait(90) { runs.allSatisfy { !$0.call.oneShots.keys.contains { $0.hasPrefix("check") } } }
    wait(0.5)
    for x in cases {
        let r = runs.filter { $0.name == x.0 }
        print("  LIVE \(x.0): warned \(r.filter { !$0.call.visibleWarnings.isEmpty }.count) of 3, should \(x.4 ? "warn" : "stay quiet")", r.lazy.compactMap { $0.call.visibleWarnings.first?.w.text }.first ?? "")
    }
    expect(runs.filter { $0.bad && !$0.call.visibleWarnings.isEmpty }.count >= 5, "real problems are reported")
    expect(runs.filter { !$0.bad && !$0.call.visibleWarnings.isEmpty }.count <= 1, "good answers are left alone")
}
