import SwiftUI

/// All waiting questions from every session as one deck: a number key answers and deals the next card.
struct SpeedRound: LabFeature {
    let title = "Speed round"
    let blurb = "Goes through every unanswered question from all sessions as one deck of cards. A number key picks and moves on, S skips, Esc leaves. Nothing is sent until you press Send at the end."
    let group = LabGroup.speed

    static func cards(_ store: Store) -> [Card] {
        store.ordered.filter { $0.live && !$0.silenced }.flatMap { c in c.q.indices.filter { !c.answered($0) }.map { Card(call: c, i: $0) } }
    }

    func view(_ slot: LabSlot) -> AnyView? {
        switch slot {
        case .inbox(let s):
            return SpeedRound.cards(s).count < 2 ? nil : AnyView(LabButton(title: "Speed round", icon: "rectangle.stack") { Deck.shared.start(s) }
                .padding(.horizontal, 12).padding(.bottom, 8).frame(maxWidth: .infinity, alignment: .leading))
        case .overlay(let s): return AnyView(DeckView(store: s, deck: Deck.shared))
        default: return nil
        }
    }

    func key(_ app: AppDelegate, _ e: NSEvent) -> Bool {
        let d = Deck.shared
        guard d.open, e.window === app.window, e.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        let ch = e.charactersIgnoringModifiers?.lowercased() ?? ""
        switch e.keyCode {
        case 53: d.close()
        case 36, 76: if !e.isARepeat { d.next() }
        case 123: d.back()
        case 124: d.next()
        default:
            if ch == "s" { d.next() } else if let n = Int(ch), n > 0, !e.isARepeat { d.pick(n - 1) }
        }
        return true
    }
}

struct Card { let call: CallModel; let i: Int }

final class Deck: ObservableObject {
    static let shared = Deck()
    @Published var open = false
    @Published var cards: [Card] = []
    @Published var at = 0

    func start(_ store: Store) { cards = SpeedRound.cards(store); at = 0; animate { open = !cards.isEmpty } }
    func close() { animate { open = false } }
    func next() { if at < cards.count { animate { at += 1 } } }
    func back() { if at > 0 { animate { at -= 1 } } }

    func pick(_ o: Int) {
        guard cards.indices.contains(at) else { return }
        let c = cards[at], q = c.call.request.questions[c.i]
        guard c.call.live, q.options.indices.contains(o) else { return }
        animate { c.call.select(c.i, o); objectWillChange.send() }
        guard q.multiSelect != true else { return }
        let here = at
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [self] in if open, at == here { next() } }
    }

    /// Calls in the deck with every question answered.
    var ready: [CallModel] {
        var out: [CallModel] = []
        for c in cards where c.call.live && c.call.skippedCount == 0 && !out.contains(where: { $0.id == c.call.id }) { out.append(c.call) }
        return out
    }
}

struct DeckView: View {
    let store: Store
    @ObservedObject var deck: Deck
    var body: some View {
        if deck.open {
            ZStack {
                T.page.opacity(0.97)
                VStack(spacing: 22) {
                    HStack(spacing: 5) {
                        ForEach(deck.cards.indices, id: \.self) { k in
                            Capsule().fill(deck.cards[k].call.answered(deck.cards[k].i) ? T.done : k == deck.at ? T.accent : T.border).frame(height: 5)
                        }
                    }.frame(maxWidth: 620)
                    if deck.cards.indices.contains(deck.at) { card(deck.cards[deck.at]).id(deck.at) } else { end }
                    Text("1–9 pick · ← back · S skip · Esc leave").font(.callout).foregroundColor(T.muted)
                }.padding(40)
            }.transition(.opacity)
        }
    }

    func card(_ c: Card) -> some View { DeckCard(call: c.call, i: c.i, deck: deck).transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity)) }

    var end: some View {
        let ready = deck.ready
        let left = deck.cards.filter { $0.call.live && !$0.call.answered($0.i) }.count
        return VStack(spacing: 14) {
            Image(systemName: "checkmark.circle").font(.system(size: 40, weight: .light)).foregroundColor(T.done)
            Text(ready.isEmpty ? "Nothing is ready to send yet" : "\(ready.count) session\(ready.count == 1 ? " is" : "s are") ready").font(.title2.bold())
            ForEach(ready) { c in
                HStack(alignment: .top) {
                    Text(c.sessionName).fontWeight(.medium).frame(width: 170, alignment: .leading)
                    Text(c.q.indices.map { c.answerText($0) }.joined(separator: " · ")).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                }.frame(maxWidth: 560)
            }
            if left > 0 { Text(left == 1 ? "1 question skipped. It stays in the inbox." : "\(left) questions skipped. They stay in the inbox.").foregroundColor(T.muted) }
            HStack(spacing: 10) {
                OutlineButton(title: "Back to the inbox") { deck.close() }
                if !ready.isEmpty { PrimaryButton(title: "Send \(ready.count == 1 ? "it" : "all \(ready.count)")", icon: "paperplane") { 
                    deck.close()
                    for c in ready { store.respond(c, c.answerResponse()) }
                    // A lab may hold one back to ask something; show that one.
                    if let held = ready.first(where: { $0.live }) { store.selected = held.id }
                } }
            }
        }
    }
}

struct DeckCard: View {
    @ObservedObject var call: CallModel
    let i: Int
    let deck: Deck
    var body: some View {
        let q = call.shown(i), multi = q.multiSelect ?? false
        VStack(alignment: .leading, spacing: 14) {
            Text("\(call.sessionName) · \(call.repo)\(call.request.branch.isEmpty ? "" : " · " + call.request.branch)").font(.callout).foregroundColor(T.muted)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    MarkdownView(text: q.question).font(.title3)
                    ForEach(q.options.indices, id: \.self) { o in
                        let on = call.q[i].picked.contains(o), (label, rec) = call.shownLabel(i, q.options[o].label)
                        Button { deck.pick(o) } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Text("\(o + 1)").font(.title3.monospacedDigit().weight(.semibold)).foregroundColor(on ? .white : T.accent).frame(width: 34, height: 34)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(on ? T.accent : T.accent.opacity(0.1)))
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack { Text(label).fontWeight(.semibold); if rec { Chip(text: "Recommended") } }
                                    if let d = q.options[o].description { Text(d).font(.callout).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true) }
                                }
                                Spacer()
                            }.padding(10).background(RoundedRectangle(cornerRadius: 10).fill(on ? T.accent.opacity(0.08) : Color.clear))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? T.accent : T.border)).contentShape(Rectangle())
                        }.buttonStyle(.plain).pointer()
                    }
                }.padding(2)
            }.frame(maxHeight: 460).fixedSize(horizontal: false, vertical: true)
            HStack {
                LinkButton(title: "Open it for previews and chat") { deck.close(); (NSApp.delegate as? AppDelegate)?.store.selected = call.id; call.tab = i }
                Spacer()
                OutlineButton(title: multi && call.answered(i) ? "Next" : "Skip") { deck.next() }
            }
        }
        .padding(22).frame(width: 620)
        .background(RoundedRectangle(cornerRadius: 16).fill(T.page).shadow(color: .black.opacity(0.15), radius: 20, y: 8))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(T.border))
    }
}
