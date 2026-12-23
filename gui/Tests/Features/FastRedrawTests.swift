import SwiftUI

func testFastRedraw() {
    turnOn()
    let texts = (0..<30).map { n in "## Reply \(n)\n\nSome **bold** text about `App/Labs.swift:\(n)` and `store`.\n\n" + (0..<12).map { "- point \($0) with *emphasis* in App/Model.swift" }.joined(separator: "\n") + "\n\n| a | b |\n|---|---|\n| 1 | 2 |\n" }
    func pass() { for t in texts { _ = Labs.shared.active.lazy.compactMap { $0.blocks(t) }.first ?? MD.parse(t) } }
    func time(_ n: Int) -> Double { let s = Date(); for _ in 0..<n { pass() }; return Date().timeIntervalSince(s) / Double(n) * 1000 }
    let slow = time(5)
    turnOn("FastRedraw")
    pass()
    let fast = time(50)
    print(String(format: "  LIVE 30 messages redrawn: %.1f ms before, %.3f ms after", slow, fast))
    expect(fast < slow / 20, "at least twenty times less work")
    let f = labFeatures.first { $0.id == "FastRedraw" } as! FastRedraw
    for n in 0..<900 { _ = f.blocks("message \(n)") }
    let before = f.hits
    _ = f.blocks("message 899")
    expect(f.hits == before + 1, "recent text survives the clean-up")
}
