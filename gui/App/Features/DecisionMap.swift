import SwiftUI

/// Where each option leads, one lane per option: first effects, then what follows from them.
struct DecisionMap: LabFeature {
    let title = "Map it out"
    let blurb = "Shows where each option leads, two steps ahead: what happens first and what follows from that, with the good and bad marked. Pick straight from the map."
    let group = LabGroup.understand
    let usesTokens = true

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .tools(let c, let i) = slot else { return nil }
        return AnyView(MapButton(call: c, st: c.lab(Maps.self), i: i))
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
    let i: Int
    var body: some View {
        LabPopover(title: "Map it out", icon: "point.3.connected.trianglepath.dotted", help: "Draw where each option leads", onOpen: { st.draw(call, i) }) {
            MapPanel(call: call, st: st, i: i).frame(width: st.lanes[i] == nil ? 300 : 820, height: st.lanes[i] == nil ? 90 : 580)
        }
    }
}

struct MapPanel: View {
    @ObservedObject var call: CallModel
    @ObservedObject var st: Maps
    let i: Int
    static let first: CGFloat = 330

    var body: some View {
        if let lanes = st.lanes[i] {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 14) {
                    Text("Where each option leads").font(.headline)
                    Spacer()
                    ForEach([(MapEffect.Tone.good, "Good for you"), (.bad, "Bad for you"), (.neutral, "Neither")], id: \.1) { t, label in
                        HStack(spacing: 4) { Image(systemName: icon(t)).foregroundColor(tint(t)); Text(label).foregroundColor(T.muted) }.font(.caption)
                    }
                }.padding(.horizontal, 20).padding(.vertical, 12)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) { ForEach(lanes) { lane($0) } }.padding(20)
                }
            }
        } else if let e = st.error[i] { Text(e).foregroundColor(T.muted).padding(30) }
        else { BusyLine(text: "Drawing where each option leads…").padding(30) }
    }

    func lane(_ l: MapLane) -> some View {
        let picked = call.q[i].picked.contains(l.id)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("\(l.id + 1). \(l.name)").font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                ForEach([MapEffect.Tone.good, .bad], id: \.self) { t in
                    let n = l.effects.reduce(0) { $0 + $1.count(t) }
                    if n > 0 { HStack(spacing: 4) { Image(systemName: icon(t)); Text("\(n)").monospacedDigit() }.font(.callout).foregroundColor(tint(t)).accessibilityLabel("\(n) \(t.rawValue)") }
                }
                if picked { Label("Picked", systemImage: "checkmark").font(.callout).foregroundColor(T.accent) }
                else if call.live { LabButton(title: "Pick", icon: "checkmark.circle") { animate { call.select(i, l.id) } } }
            }
            HStack(spacing: 34) {
                Text("First").frame(width: Self.first, alignment: .leading)
                if l.effects.contains(where: { !$0.then.isEmpty }) { Text("Then") }
            }.font(.caption.weight(.semibold)).foregroundColor(T.muted)
            ForEach(l.effects) { e in
                HStack(spacing: 8) {
                    box(e).frame(width: Self.first)
                    if !e.then.isEmpty {
                        Image(systemName: "arrow.right").foregroundColor(T.muted).frame(width: 18)
                        VStack(spacing: 6) { ForEach(e.then) { box($0) } }
                    } else { Spacer(minLength: 0) }
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(picked ? T.faint : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(picked ? T.accent : T.border))
    }

    func box(_ e: MapEffect) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: icon(e.tone)).foregroundColor(tint(e.tone)).accessibilityLabel(e.tone.rawValue)
            Text(inlineMarkdown(e.text)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.callout).padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 7).fill(tint(e.tone).opacity(0.1)))
    }

    func icon(_ t: MapEffect.Tone) -> String { t == .good ? "checkmark.circle.fill" : t == .bad ? "exclamationmark.triangle.fill" : "minus.circle" }
    func tint(_ t: MapEffect.Tone) -> Color { t == .good ? T.done : t == .bad ? .red : T.muted }
}
