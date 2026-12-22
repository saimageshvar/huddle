import SwiftUI

/// Marks options that are hard to take back and asks for a deliberate press before one is sent.
struct OneWayDoor: LabFeature {
    let title = "One-way door"
    let blurb = "Options that delete, publish, deploy, force-push or run migrations get a \"Hard to undo\" mark. Sending one takes a one-second press and hold. Works on wording only, no model call."
    let group = LabGroup.send
    let holdOrder = 20

    func view(_ slot: LabSlot) -> AnyView? {
        switch slot {
        case .option(let c, let i, let oi):
            guard let w = OneWay.match(c.request.questions[i].options[oi]) else { return nil }
            return AnyView(Label("Hard to undo", systemImage: "arrow.right.to.line").font(.caption.weight(.medium)).foregroundColor(T.note).padding(.top, 3).help("It says “\(w)”"))
        case .window(let s, let c): return AnyView(OneWaySheet(store: s, call: c, st: c.lab(OneWay.self), feature: self))
        default: return nil
        }
    }

    func holds(_ store: Store, _ call: CallModel, _ r: Response) -> Bool {
        guard r.kind == "answer" else { return false }
        let found = OneWay.picks(call)
        guard !found.isEmpty else { return false }
        withAnimation(Motion.quick) { call.lab(OneWay.self).ask = (r, found) }
        return true
    }

    /// Esc closes the sheet; the answering keys wait until it is gone.
    func key(_ app: AppDelegate, _ e: NSEvent) -> Bool {
        guard e.window === app.window, let st = app.store.current?.lab(OneWay.self), st.ask != nil, !e.modifierFlags.contains(.command) || e.keyCode == 36 else { return false }
        if e.keyCode == 53 { animate { st.ask = nil } }
        return true
    }
}

final class OneWay: LabState {
    @Published var ask: (response: Response, picks: [(label: String, words: String)])?

    private static let risky = try! NSRegularExpression(pattern: #"\b(delet(?:e|es|ing)|drop(?:s|ping)?(?= (?:the |all |a )?(?:\w+ )?(?:table|column|database|index|data|cache|branch))|destroy(?:s|ing)?|purg(?:e|es|ing)|wip(?:e|es|ing)|truncat(?:e|es|ing)|overwrit(?:e|es|ing)|force[- ]push(?:es|ing)?|rewrit(?:e|es|ing) (?:the )?(?:git )?history|irreversibl[ey]|permanent(?:ly)?|for good|cannot be undone|can't be undone|(?:to|in|on) prod(?:uction)?|publish(?:es|ing)?|deploy(?:s|ing)?|run (?:the )?migrations?|revok(?:e|es|ing)|rotat(?:e|es|ing) (?:the )?(?:key|secret|credential|token)s?|emails? (?:all |the )?(?:customer|user)s?)\b"#, options: .caseInsensitive)
    private static let negation = try! NSRegularExpression(pattern: #"\b(no|not|never|without|avoids?|don't|doesn't|won't|cannot|can't|nothing|instead of|rather than|keeps?|before|stops?|prevents?)(\W+\w+){0,3}\W*$"#, options: .caseInsensitive)

    /// The words that make an option hard to undo, unless they are said to be avoided ("without deleting").
    static func match(_ o: Option) -> String? {
        for s in [cleanLabel(o.label).0, o.description ?? ""] {
            for m in risky.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
                guard let r = Range(m.range, in: s) else { continue }
                let word = String(s[r]), before = String(s[..<r.lowerBound])
                let own = word.lowercased().contains("undone")
                if own || negation.firstMatch(in: before, range: NSRange(before.startIndex..., in: before)) == nil { return word }
            }
        }
        return nil
    }

    static func picks(_ c: CallModel) -> [(label: String, words: String)] {
        c.q.indices.flatMap { i in
            let opts = c.request.questions[i].options
            return c.q[i].picked.filter { $0 < opts.count }.sorted().compactMap { o in match(opts[o]).map { ("\(c.header(i)): \(cleanLabel(opts[o].label).0)", $0) } }
        }
    }
}

struct OneWaySheet: View {
    let store: Store
    let call: CallModel
    @ObservedObject var st: OneWay
    let feature: OneWayDoor
    var body: some View {
        if let a = st.ask {
            LabSheet(icon: "arrow.right.to.line", title: a.picks.count == 1 ? "This is hard to undo" : "These are hard to undo") {
                ForEach(Array(a.picks.enumerated()), id: \.offset) { _, p in
                    VStack(alignment: .leading, spacing: 2) { Text(p.label).fontWeight(.medium); Text("It says “\(p.words)”.").font(.callout).foregroundColor(T.muted) }
                }
                HStack {
                    Spacer()
                    OutlineButton(title: "Go back") { animate { st.ask = nil } }
                    HoldButton(title: "Hold to send") { let r = a.response; animate { st.ask = nil }; store.release(feature, call, r) }
                }
            }
        }
    }
}

/// A button that needs a press held for a second; letting go early cancels.
struct HoldButton: View {
    let title: String
    let action: () -> Void
    @StateObject private var down = Flag()
    var body: some View {
        Text(title).fontWeight(.semibold).foregroundColor(.white).padding(.horizontal, 16).padding(.vertical, 8)
            .background(alignment: .leading) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        T.note.opacity(0.65)
                        T.note.frame(width: down.on ? g.size.width : 0).animation(.linear(duration: down.on ? 1 : 0.15), value: down.on)
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .contentShape(Rectangle())
            .onLongPressGesture(minimumDuration: 1, maximumDistance: 30, perform: action) { down.on = $0 }
            .pointer()
            .accessibilityElement().accessibilityLabel(title).accessibilityAddTraits(.isButton).accessibilityAction { action() }
    }
}
