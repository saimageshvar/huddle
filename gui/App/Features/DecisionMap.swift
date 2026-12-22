import SwiftUI

/// A picture of where each option leads: first effects, then what follows from them.
struct DecisionMap: LabFeature {
    let title = "Map it out"
    let blurb = "Draws where each option leads, two steps ahead: what happens first and what follows from that, with good and bad outcomes in different colours."
    let group = LabGroup.understand
    let usesTokens = true

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .tools(let c, let i) = slot else { return nil }
        return AnyView(MapButton(call: c, st: c.lab(Maps.self), i: i))
    }
}

struct MapNode: Identifiable {
    let id: Int
    let parent: Int?
    let column: Int
    let text: String
    let tone: String
    var y: CGFloat = 0
}

final class Maps: LabState {
    @Published var nodes: [Int: [MapNode]] = [:]
    @Published var error: [Int: String] = [:]
    @Published var busy = Set<Int>()

    func draw(_ c: CallModel, _ i: Int) {
        guard nodes[i] == nil, busy.insert(i).inserted else { return }
        error[i] = nil
        let effect: [String: Any] = ["text": ["type": "string", "description": "At most nine words."], "tone": ["type": "string", "enum": ["good", "bad", "neutral"], "description": "For the user."]]
        var first = effect
        first["then"] = ["type": "array", "maxItems": 2, "items": ["type": "object", "required": ["text", "tone"], "properties": effect]]
        let schema: [String: Any] = ["type": "object", "required": ["options"], "properties": ["options": ["type": "array", "items": [
            "type": "object", "required": ["option", "effects"], "properties": [
                "option": ["type": "integer", "description": "Option number from 1."],
                "effects": ["type": "array", "maxItems": 3, "items": ["type": "object", "required": ["text", "tone", "then"], "properties": first]]]]]]]
        let prompt = """
        Map where each option of Q\(i + 1) leads. For every option give 2 or 3 first effects, and for each up to 2 things that follow from it later. Be concrete about this project: check the code or transcript instead of listing generic pros and cons. Include the uncomfortable ones. Plain words, at most nine per effect.

        """ + c.checkContext(i)
        let q = c.request.questions[i]
        c.labCheck("map\(i)", prompt, schema: schema, reads: true, model: "sonnet") { [weak self] d, err in
            guard let self else { return }
            self.busy.remove(i)
            let n = Self.layout(q, d?["options"] as? [[String: Any]] ?? [])
            if n.isEmpty { self.error[i] = err ?? "No map came back. Try again." } else { self.nodes[i] = n }
        }
    }

    static let row: CGFloat = 54

    /// Leaves take one row each; a parent sits in the middle of its children.
    static func layout(_ q: Question, _ options: [[String: Any]]) -> [MapNode] {
        var out: [MapNode] = []
        var y: CGFloat = 0
        func add(_ parent: Int?, _ col: Int, _ text: String, _ tone: String, _ kids: [[String: Any]]) -> Int {
            let id = out.count
            out.append(MapNode(id: id, parent: parent, column: col, text: text, tone: tone))
            let ids = kids.compactMap { k in (k["text"] as? String).map { add(id, col + 1, $0, k["tone"] as? String ?? "neutral", k["then"] as? [[String: Any]] ?? []) } }
            if let a = ids.first, let b = ids.last { out[id].y = (out[a].y + out[b].y) / 2 } else { out[id].y = y; y += row }
            return id
        }
        for o in options.sorted(by: { ($0["option"] as? Int ?? 0) < ($1["option"] as? Int ?? 0) }) {
            guard let k = o["option"] as? Int, q.options.indices.contains(k - 1), let e = o["effects"] as? [[String: Any]], !e.isEmpty else { continue }
            _ = add(nil, 0, "\(k). \(cleanLabel(q.options[k - 1].label).0)", "option", e)
            y += 14
        }
        return out
    }
}

struct MapButton: View {
    let call: CallModel
    @ObservedObject var st: Maps
    let i: Int
    var body: some View {
        LabPopover(title: "Map it out", icon: "point.3.connected.trianglepath.dotted", help: "Draw where each option leads", onOpen: { st.draw(call, i) }) {
            MapPanel(st: st, i: i).frame(width: 900, height: 560)
        }
    }
}

struct MapPanel: View {
    @ObservedObject var st: Maps
    let i: Int
    static let box = CGSize(width: 230, height: 42), gap: CGFloat = 60

    var body: some View {
        if let nodes = st.nodes[i] {
            let height = (nodes.map(\.y).max() ?? 0) + Self.box.height
            ScrollView([.vertical, .horizontal]) {
                ZStack(alignment: .topLeading) {
                    ForEach(nodes.filter { $0.parent != nil }) { n in
                        let p = nodes[n.parent!]
                        Path { path in
                            let a = CGPoint(x: x(p) + Self.box.width, y: p.y + Self.box.height / 2), b = CGPoint(x: x(n), y: n.y + Self.box.height / 2)
                            path.move(to: a)
                            path.addCurve(to: b, control1: CGPoint(x: a.x + Self.gap / 2, y: a.y), control2: CGPoint(x: b.x - Self.gap / 2, y: b.y))
                        }.stroke(tint(n).opacity(0.5), lineWidth: 1.5)
                    }
                    ForEach(nodes) { n in
                        Text(n.text).font(.callout).fontWeight(n.column == 0 ? .semibold : .regular).lineLimit(2).minimumScaleFactor(0.85)
                            .foregroundColor(n.column == 0 ? .white : .primary)
                            .padding(.horizontal, 10).frame(width: Self.box.width, height: Self.box.height, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8).fill(n.column == 0 ? T.accent : tint(n).opacity(0.12)))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(n.column == 0 ? Color.clear : tint(n).opacity(0.5)))
                            .offset(x: x(n), y: n.y).help(n.text)
                    }
                }.frame(width: 3 * Self.box.width + 2 * Self.gap, height: height, alignment: .topLeading).padding(24)
            }
        } else if let e = st.error[i] { Text(e).foregroundColor(T.muted).padding(30) }
        else { BusyLine(text: "Drawing where each option leads…") }
    }

    func x(_ n: MapNode) -> CGFloat { CGFloat(n.column) * (Self.box.width + Self.gap) }
    func tint(_ n: MapNode) -> Color { n.tone == "good" ? T.done : n.tone == "bad" ? .red : T.muted }
}
