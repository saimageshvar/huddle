import SwiftUI

/// Where each option leads, one row per option: first effects, then what follows from them.
struct DecisionMap: LabFeature {
    let title = "Map it out"
    let blurb = "Shows where each option leads, two steps ahead: what happens first and what follows from that, with the good and bad marked. Pick straight from the map."
    let group = LabGroup.understand
    let usesTokens = true
    let rank = 1
    let peekTitle = "Where each option leads"

    func view(_ slot: LabSlot) -> AnyView? {
        switch slot {
        case .tools(let c, let i): return AnyView(MapButton(call: c, st: c.lab(Maps.self), peek: c.peek, i: i))
        case .peek(let c, let i): return AnyView(MapPeek(call: c, st: c.lab(Maps.self), i: i))
        default: return nil
        }
    }
}

struct MapEffect: Identifiable {
    enum Tone: String { case good, bad, neutral }
    let id = UUID()
    let text: String
    let tone: Tone
    let then: [MapEffect]

    init?(_ d: [String: Any]) {
        guard let t = d["text"] as? String, !t.isEmpty else { return nil }
        text = t
        tone = (d["tone"] as? String).flatMap(Tone.init) ?? .neutral
        then = (d["then"] as? [[String: Any]] ?? []).compactMap(MapEffect.init)
    }

    func count(_ t: Tone) -> Int { (tone == t ? 1 : 0) + then.reduce(0) { $0 + $1.count(t) } }
}

struct MapLane: Identifiable { let id: Int; let name: String; let effects: [MapEffect] }

final class Maps: LabState {
    @Published var lanes: [Int: [MapLane]] = [:]
    @Published var error: [Int: String] = [:]
    @Published var busy = Set<Int>()

    func draw(_ c: CallModel, _ i: Int) {
        guard lanes[i] == nil, busy.insert(i).inserted else { return }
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
            let n = Self.lanes(q, d?["options"] as? [[String: Any]] ?? [])
            if n.isEmpty { self.error[i] = err ?? "No map came back. Try again." } else { self.lanes[i] = n }
        }
    }

    static func lanes(_ q: Question, _ options: [[String: Any]]) -> [MapLane] {
        var seen = Set<Int>()
        return options.compactMap { o -> MapLane? in
            guard let k = o["option"] as? Int, q.options.indices.contains(k - 1) else { return nil }
            let e = (o["effects"] as? [[String: Any]] ?? []).compactMap(MapEffect.init)
            guard !e.isEmpty, seen.insert(k).inserted else { return nil }
            return MapLane(id: k - 1, name: cleanLabel(q.options[k - 1].label).0, effects: e)
        }.sorted { $0.id < $1.id }
    }
}

struct MapButton: View {
    let call: CallModel
    @ObservedObject var st: Maps
    @ObservedObject var peek: PeekState
    let i: Int
    var body: some View {
        LabButton(title: "Map it out", icon: "arrow.triangle.branch", active: peek.centre[i] == "DecisionMap") { press() }
            .help("Draw where each option leads")
    }

    func press() {
        call.openPeek(i, "DecisionMap", centre: true)
        if st.error[i] == nil { animate { st.draw(call, i) } }
    }
}

/// Columns that split the width by share, each as tall as it needs.
struct Shares: Layout {
    let parts: [CGFloat]
    static let gap: CGFloat = 16

    private func width(_ k: Int, _ total: CGFloat) -> CGFloat {
        max(0, total * parts[k] / parts.reduce(0, +) - (k == parts.count - 1 ? 0 : Self.gap))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 800, height: 0)).width
        return CGSize(width: w, height: subviews.indices.map { subviews[$0].sizeThatFits(ProposedViewSize(width: width($0, w), height: nil)).height }.max() ?? 0)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX
        for k in subviews.indices {
            subviews[k].place(at: CGPoint(x: x, y: b.minY), proposal: ProposedViewSize(width: width(k, b.width), height: nil))
            x += b.width * parts[k] / parts.reduce(0, +)
        }
    }
}

struct MapPeek: View {
    @ObservedObject var call: CallModel
    @ObservedObject var st: Maps
    let i: Int
    static let option: CGFloat = 210, first: CGFloat = 309, then: CGFloat = 289

    var body: some View {
        if let lanes = st.lanes[i] {
            VStack(alignment: .leading, spacing: 0) {
                Shares(parts: [Self.option, Self.first, Self.then]) { heading("Option"); heading("First"); heading("Then") }.padding(.bottom, 15)
                Hairline()
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(lanes) { l in
                            if l.id != lanes.first?.id { Hairline() }
                            lane(l).padding(.top, 18).padding(.bottom, l.id == lanes.last?.id ? 4 : 18)
                        }
                    }
                }
            }.foregroundColor(T.ink)
        } else if let e = st.error[i] { PeekRetry(text: e, title: "Try again", live: call.live) { animate { st.draw(call, i) } } }
        else { BusyLine(text: "Drawing where each option leads…").frame(maxWidth: .infinity, alignment: .leading) }
    }

    func heading(_ t: String) -> some View { Text(t).type(.meta).foregroundColor(T.muted).frame(maxWidth: .infinity, alignment: .leading) }

    func lane(_ l: MapLane) -> some View {
        Shares(parts: [Self.option, Self.first + Self.then]) {
            VStack(alignment: .leading, spacing: 5) {
                Text("\(l.id + 1). \(l.name)").type(.option).fixedSize(horizontal: false, vertical: true)
                    .help([MapEffect.Tone.good, .bad].map { t in "\(l.effects.reduce(0) { $0 + $1.count(t) }) \(t.rawValue)" }.joined(separator: ", "))
                if call.q[i].picked.contains(l.id) { Tag(text: "Picked", tint: .blue, icon: "checkmark") }
                else if call.live { LinkButton(title: "Pick") { animate { call.select(i, l.id) } }.accessibilityLabel("Pick option \(l.id + 1)") }
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 9) {
                ForEach(l.effects) { e in
                    Shares(parts: [Self.first, Self.then]) {
                        effect(e)
                        VStack(alignment: .leading, spacing: 9) { ForEach(e.then) { effect($0) } }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }

    func effect(_ e: MapEffect) -> some View {
        HStack(alignment: .top, spacing: 8) {
            mark(e.tone).frame(width: 16, height: 16).padding(.top, 1).help(word(e.tone)).accessibilityElement().accessibilityLabel(word(e.tone))
            Text(inlineMarkdown(e.text)).type(.small).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    @ViewBuilder func mark(_ t: MapEffect.Tone) -> some View {
        if t == .neutral { Circle().fill(T.knob).frame(width: 6, height: 6) }
        else {
            let c = t == .good ? Tint.green : Tint.red
            Image(systemName: t == .good ? "plus" : "minus").font(.system(size: 8, weight: .bold)).foregroundColor(c.fg)
                .frame(width: 16, height: 16).background(Circle().fill(c.bg))
        }
    }

    func word(_ t: MapEffect.Tone) -> String { t == .good ? "Good for you" : t == .bad ? "Bad for you" : "Neither good nor bad" }
}
