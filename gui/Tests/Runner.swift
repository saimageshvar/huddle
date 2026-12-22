import SwiftUI
import AppKit

/// A small runner: no XCTest in the Command Line Tools. Views are drawn off screen, so a run never shows a window.
var failures = 0
var checks = 0

func expect(_ ok: @autoclosure () -> Bool, _ what: String, line: Int = #line, file: String = #fileID) {
    checks += 1
    if !ok() { failures += 1; print("  FAIL \(file):\(line) \(what)") }
}

/// Runs the main loop until the condition holds or the time is up.
@discardableResult
func wait(_ seconds: Double, until done: () -> Bool = { false }) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end { if done() { return true }; RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    return done()
}

func option(_ l: String, _ d: String? = nil, preview: String? = nil) -> Option { Option(label: l, description: d, preview: preview) }

let twoQuestions = [
    Question(question: "Which cache should the session store use?", header: "Cache", multiSelect: false, options: [
        option("Redis (Recommended)", "Shared across servers. Adds a service to run."),
        option("In memory", "No new service. Lost on every restart."),
        option("Delete the cache", "Drops the cache table for good.")]),
    Question(question: "Which checks run before merge?", header: "Checks", multiSelect: true, options: [
        option("Lint", "Fast style checks."), option("Unit tests", "Two minutes."), option("Browser tests", "Twenty minutes, sometimes flaky.")]),
]

func makeRequest(_ qs: [Question] = twoQuestions, session: String = "aaaa1111-test", cwd: String = "/tmp", title: String = "Session cache", branch: String = "main",
                 transcript: String = "") -> Request {
    Request(sessionId: session, cwd: cwd, transcriptPath: transcript, title: title, branch: branch, questions: qs, hookPid: 0, late: nil)
}

/// A call whose hook end is a real socket, so what would reach the agent can be read back.
func openCall(_ store: Store, _ r: Request = makeRequest()) -> (call: CallModel, hook: Int32) {
    var fds: [Int32] = [0, 0]
    socketpair(AF_UNIX, SOCK_STREAM, 0, &fds)
    store.add(r, fd: fds[0])
    return (store.calls.last!, fds[1])
}

func received(_ fd: Int32) -> Response? {
    var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
    guard poll(&p, 1, 0) > 0, let l = readLine(fd) else { return nil }
    return try? JSONDecoder().decode(Response.self, from: l)
}

func turnOn(_ ids: String...) {
    Labs.shared.allOff()
    for f in labFeatures where ids.contains(f.id) { Labs.shared.set(f, true) }
    expect(Labs.shared.active.count == ids.count, "every named lab exists: \(ids)")
}

func shot<V: View>(_ name: String, _ v: V, _ size: CGSize = CGSize(width: 1180, height: 760)) {
    guard let dir = ProcessInfo.processInfo.environment["HUDDLE_SHOTS"] else { return }
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    let h = NSHostingView(rootView: v.frame(width: size.width, height: size.height).background(T.page))
    w.contentView = h
    wait(0.6)
    h.layoutSubtreeIfNeeded()
    guard let rep = h.bitmapImageRepForCachingDisplay(in: h.bounds) else { return }
    h.cacheDisplay(in: h.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    w.contentView = nil
}

/// Set by --live: tests that call the real model run only then.
let live = CommandLine.arguments.contains("--live")

@main enum Tests {
    static func main() {
        _ = NSApplication.shared
        NSApp.appearance = NSAppearance(named: .aqua)
        let only = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("--") }
        for (name, run) in allTests where only.isEmpty || only.contains(name) {
            Labs.shared.allOff()
            OneShot.fake = nil
            run()
        }
        print(failures == 0 ? "ok: \(checks) checks in \(only.joined(separator: " "))" : "\(failures) of \(checks) checks failed in \(only.joined(separator: " "))")
        exit(failures == 0 ? 0 : 1)
    }
}

func keyPress(_ w: NSWindow, _ code: UInt16, _ chars: String, _ mods: NSEvent.ModifierFlags = []) -> NSEvent {
    NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: w.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)!
}
