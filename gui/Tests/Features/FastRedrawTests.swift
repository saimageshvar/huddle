import SwiftUI

func testFastRedraw() {
    turnOn()
    let texts = (0..<30).map { n in "## Reply \(n)\n\nSome **bold** text about `App/Labs.swift:\(n)` and `store`.\n\n" + (0..<12).map { "- point \($0) with *emphasis* in App/Model.swift" }.joined(separator: "\n") + "\n\n| a | b |\n|---|---|\n| 1 | 2 |\n" }
    let root = FileManager.default.currentDirectoryPath
    func pass() { for t in texts { _ = Labs.shared.active.lazy.compactMap { $0.blocks(t, root) }.first ?? MarkdownView.blocks(t, root) } }
    func time(_ n: Int) -> Double { let s = Date(); for _ in 0..<n { pass() }; return Date().timeIntervalSince(s) / Double(n) * 1000 }
    let slow = time(5)
    turnOn("FastRedraw")
    pass()
    let fast = time(50)
    print(String(format: "  LIVE 30 messages redrawn: %.1f ms before, %.3f ms after", slow, fast))
    expect(fast < slow / 20, "at least twenty times less work")
    let f = labFeatures.first { $0.id == "FastRedraw" } as! FastRedraw
    let a = f.blocks("see Labs.swift", nil)!, b = f.blocks("see App/Labs.swift", root)!
    if case .paragraph(_, let t) = a[0], case .paragraph(_, let u) = b[0] {
        expect(!t.runs.contains { $0.link != nil } && u.runs.contains { $0.link != nil }, "with and without links are kept apart")
    }
    for n in 0..<900 { _ = f.blocks("message \(n)", nil) }
    let before = f.hits
    _ = f.blocks("message 899", nil)
    expect(f.hits == before + 1, "recent text survives the clean-up")
}
