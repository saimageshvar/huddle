import SwiftUI

/// Keeps parsed Markdown, so a long chat does not re-read every message each time one word streams in.
final class FastRedraw: LabFeature {
    let title = "Fast redraw"
    let blurb = "Remembers how each message was laid out instead of working it out again on every new word. Helps most in long chats."
    let group = LabGroup.speed

    private struct Key: Hashable { let text: String; let root: String? }
    private var kept: [Key: (blocks: [MDBlock], used: Int)] = [:]
    private var clock = 0
    private(set) var hits = 0

    static let limit = 400

    func blocks(_ text: String, _ linkRoot: String?) -> [MDBlock]? {
        let k = Key(text: text, root: linkRoot)
        clock += 1
        if let b = kept[k] { hits += 1; kept[k]!.used = clock; return b.blocks }
        let b = MarkdownView.blocks(text, linkRoot)
        if kept.count >= Self.limit {
            for old in kept.sorted(by: { $0.value.used < $1.value.used }).prefix(Self.limit / 2) { kept[old.key] = nil }
        }
        kept[k] = (b, clock)
        return b
    }
}
