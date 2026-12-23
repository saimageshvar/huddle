import SwiftUI

/// Keeps parsed Markdown, so a long chat does not re-read every message each time one word streams in.
final class FastRedraw: LabFeature {
    let title = "Fast redraw"
    let blurb = "Remembers how each message was laid out instead of working it out again on every new word. Helps most in long chats."
    let group = LabGroup.speed

    private var kept: [String: (blocks: [MDBlock], used: Int)] = [:]
    private var clock = 0
    private(set) var hits = 0

    static let limit = 400

    func blocks(_ text: String) -> [MDBlock]? {
        clock += 1
        if let b = kept[text] { hits += 1; kept[text]!.used = clock; return b.blocks }
        let b = MD.parse(text)
        if kept.count >= Self.limit {
            for old in kept.sorted(by: { $0.value.used < $1.value.used }).prefix(Self.limit / 2) { kept[old.key] = nil }
        }
        kept[text] = (b, clock)
        return b
    }
}
