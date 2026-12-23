import SwiftUI

/// A reply may end with a fenced ```huddle JSON block for the app (suggested actions, confidence). It is never shown:
/// this strips it, and while the reply streams also hides a half-written opening fence.
func splitReply(_ text: String) -> (body: String, block: [String: Any]?) {
    let fence = "```huddle"
    if let r = text.range(of: fence, options: .backwards) {
        let body = String(text[..<r.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        var json = String(text[r.upperBound...])
        if let end = json.range(of: "```") { json = String(json[..<end.lowerBound]) }
        return (body, (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any])
    }
    for n in stride(from: fence.count - 1, through: 1, by: -1) where text.hasSuffix(String(fence.prefix(n))) {
        return (String(text.dropLast(n)), nil)
    }
    return (text, nil)
}

struct ReplyChip: Identifiable {
    let id: Int
    let label: String
    var steps: [(tool: String, args: [String: Any])] = []
    var say: String?
}

/// The changes a button makes. Older replies name one tool; a note tucked into a pick's arguments becomes its own step.
private func chipSteps(_ c: [String: Any]) -> [(tool: String, args: [String: Any])] {
    (c["actions"] as? [[String: Any]] ?? [c]).flatMap { a -> [(tool: String, args: [String: Any])] in
        guard let name = a["tool"] as? String else { return [] }
        let tool = name.replacingOccurrences(of: "mcp__huddle__", with: "")
        var args = a["args"] as? [String: Any] ?? [:]
        guard ["select_options", "set_other"].contains(tool), let note = args.removeValue(forKey: "note") as? String, !note.isEmpty else { return [(tool, args)] }
        var n: [String: Any] = ["text": note]
        n["q"] = args["q"]
        return [(tool, args), ("set_note", n)]
    }
}

/// True when the label offers a pick and a note but the steps leave one out.
private func fallsShort(_ label: String, _ tools: [String]) -> Bool {
    func says(_ p: String) -> Bool { label.range(of: "\\b(\(p))\\b", options: [.regularExpression, .caseInsensitive]) != nil }
    guard says("select|pick|choose|go with"), says("notes?") else { return false }
    return !tools.contains("set_note") || !tools.contains { $0 == "select_options" || $0 == "set_other" }
}

func replyChips(_ block: [String: Any]?) -> [ReplyChip] {
    ((block?["chips"] as? [[String: Any]]) ?? []).prefix(4).enumerated().compactMap { n, c in
        guard let l = c["label"] as? String, !l.isEmpty else { return nil }
        if let say = c["say"] as? String, !say.isEmpty { return ReplyChip(id: n, label: l, say: say) }
        let steps = chipSteps(c)
        if steps.isEmpty { return nil }
        if fallsShort(l, steps.map(\.tool)) { return ReplyChip(id: n, label: l, say: l + ". Make both changes now.") }
        return ReplyChip(id: n, label: l, steps: steps)
    }
}

extension CallModel {
    func runChip(_ qi: Int, _ c: ReplyChip) {
        if let say = c.say { sendChat(qi, say); return }
        lastChatQ = qi
        let had = Set(threads[qi].map(\.id))
        for s in c.steps {
            var a = s.args
            if a["q"] == nil { a["q"] = qi + 1 }
            if s.tool == "set_note", a["mode"] == nil { a["mode"] = "append" }
            // A second press must not write the same note twice.
            if a["mode"] as? String == "append", let t = a["text"] as? String, !t.isEmpty, q.indices.contains((a["q"] as? Int ?? 0) - 1), q[(a["q"] as! Int) - 1].note.contains(t) { continue }
            let r = perform(s.tool, a)
            if !r.ok { flash = r.text }
        }
        // One made-up turn for the button, so its changes share one Undo.
        chipTurn -= 1
        for k in threads[qi].indices where !had.contains(threads[qi][k].id) { threads[qi][k].action?.turn = chipTurn }
    }
}

struct ReplyChipsView: View {
    @ObservedObject var call: CallModel
    let i: Int
    let chips: [ReplyChip]
    var body: some View {
        FlowRow(spacing: 6) {
            ForEach(chips) { c in
                Button { animate { call.runChip(i, c) } } label: {
                    HStack(spacing: 4) { Image(systemName: c.say == nil ? "wand.and.stars" : "text.bubble"); Text(c.label).lineLimit(2).multilineTextAlignment(.leading) }
                        .font(.caption.weight(.semibold)).padding(.horizontal, 9).padding(.vertical, 4)
                        .foregroundColor(T.accent).background(RoundedRectangle(cornerRadius: 12).fill(T.accent.opacity(0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.accent.opacity(0.5))).hoverTint(12)
                }.buttonStyle(.plain).pointer()
            }
        }
    }
}

/// Lays children out left to right, wrapping to new lines.
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    /// Its own size, or squeezed into the row when it is wider than that.
    private func size(_ s: LayoutSubview, _ w: CGFloat) -> CGSize {
        let own = s.sizeThatFits(.unspecified)
        return own.width > w ? s.sizeThatFits(ProposedViewSize(width: w, height: nil)) : own
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let sz = size(s, w)
            if x > 0 && x + sz.width > w { x = 0; y += line + spacing; line = 0 }
            x += sz.width + spacing; line = max(line, sz.height); maxX = max(maxX, x - spacing)
        }
        return CGSize(width: maxX, height: y + line)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, line: CGFloat = 0
        for s in subviews {
            let sz = size(s, b.width)
            if x > b.minX && x + sz.width > b.maxX + 0.5 { x = b.minX; y += line + spacing; line = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; line = max(line, sz.height)
        }
    }
}

/// The assistant's own estimate of a recommendation and the best argument against it.
struct ConfidenceView: View {
    @ObservedObject var call: CallModel
    let i: Int
    let block: [String: Any]
    var body: some View {
        let level = (block["confidence"] as? String ?? "").lowercased()
        let dissent = block["dissent"] as? String ?? ""
        if ["high", "medium", "low"].contains(level) {
            VStack(alignment: .leading, spacing: 4) {
                FlowRow(spacing: 6) {
                    Image(systemName: level == "high" ? "gauge.with.dots.needle.67percent" : level == "medium" ? "gauge.with.dots.needle.50percent" : "gauge.with.dots.needle.0percent")
                    Text("Assistant's confidence: \(level)").fontWeight(.semibold)
                    if level == "low" && call.live { LinkButton(title: "Ask the advisor") { call.askAdvisor(i) } }
                }.font(.caption).foregroundColor(level == "low" ? T.note : T.muted)
                if !dissent.isEmpty {
                    Text(inlineMarkdown("Strongest case against: " + dissent)).font(.caption).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}
