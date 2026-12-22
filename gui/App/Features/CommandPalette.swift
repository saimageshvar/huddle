import SwiftUI

/// ⌘K: jump to any question, pick an answer or run an action by typing a few letters.
struct CommandPalette: LabFeature {
    let title = "Command palette"
    let blurb = "Press ⌘K and type a few letters to jump to any waiting question, pick an option, send, zoom the chat, or switch a lab on or off without opening Settings."
    let group = LabGroup.speed

    func key(_ app: AppDelegate, _ e: NSEvent) -> Bool {
        let st = PaletteState.shared
        guard e.window === app.window else { return false }
        if e.modifierFlags.intersection([.command, .shift, .option, .control]) == .command, e.charactersIgnoringModifiers?.lowercased() == "k" {
            st.open ? st.close() : st.show(app)
            return true
        }
        guard st.open else { return false }
        switch e.keyCode {
        case 53: st.close()
        case 36, 76: st.runSelected()
        case 125: st.move(1)
        case 126: st.move(-1)
        default: return false
        }
        return true
    }

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .overlay = slot else { return nil }
        return AnyView(PaletteView(st: PaletteState.shared))
    }
}

struct PaletteItem: Identifiable {
    let id: String
    let title: String
    let detail: String
    let icon: String
    let run: () -> Void
}

/// Every letter of the query in order; runs of letters and word starts count more. Nil when it does not match.
func fuzzy(_ query: String, _ text: String) -> Int? {
    let q = Array(query.lowercased().filter { !$0.isWhitespace }), t = Array(text.lowercased())
    if q.isEmpty { return 0 }
    var best: Int?
    for start in t.indices where t[start] == q[0] {
        var k = 0, score = 0, last = -2
        for j in start..<t.count where k < q.count && t[j] == q[k] {
            score += last == j - 1 ? 6 : 1
            if j == 0 || !t[j - 1].isLetter && !t[j - 1].isNumber { score += 8 }
            last = j; k += 1
        }
        if k == q.count { best = max(best ?? .min, score * 100 - start - t.count / 4) }
    }
    return best
}

final class PaletteState: ObservableObject {
    static let shared = PaletteState()
    @Published var open = false
    @Published var query = "" { didSet { at = 0 } }
    @Published var at = 0
    var items: [PaletteItem] = []

    func show(_ app: AppDelegate) {
        items = Self.items(app)
        query = ""
        animate { open = true }
    }

    func close() { animate { open = false } }

    var shown: [PaletteItem] {
        if query.isEmpty { return Array(items.prefix(9)) }
        return Array(items.compactMap { i in fuzzy(query, i.title + " " + i.detail).map { (i, $0) } }.sorted { $0.1 > $1.1 }.prefix(9).map { $0.0 })
    }

    func move(_ d: Int) { let n = shown.count; if n > 0 { at = (at + d + n) % n } }

    func runSelected() {
        let s = shown
        guard s.indices.contains(at) else { return }
        close()
        s[at].run()
    }

    static func items(_ app: AppDelegate) -> [PaletteItem] {
        var out: [PaletteItem] = []
        let store = app.store
        if let c = store.current, c.live {
            if c.tab < c.q.count {
                let i = c.tab
                for (o, opt) in c.request.questions[i].options.enumerated() {
                    out.append(PaletteItem(id: "pick\(o)", title: "Pick \(o + 1). \(cleanLabel(opt.label).0)", detail: c.header(i), icon: "largecircle.fill.circle") { animate { c.select(i, o) } })
                }
                out.append(PaletteItem(id: "chat", title: "Ask about this question", detail: "Chat", icon: "bubble.left") { app.reveal(questionPane: false, c); DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { focusField("q\(i).chat") } })
                out.append(PaletteItem(id: "note", title: "Write a note", detail: "For the agent", icon: "square.and.pencil") { app.reveal(questionPane: true, c); c.noteOpen.insert(i); focusField("q\(i).note") })
                out.append(PaletteItem(id: "advisor", title: "Ask the advisor", detail: "Chat", icon: "person.2.wave.2") { app.reveal(questionPane: false, c); c.askAdvisor(i) })
            }
            for k in c.q.indices where k != c.tab { out.append(PaletteItem(id: "q\(k)", title: "Go to \(c.header(k))", detail: c.answered(k) ? "Answered" : "Not answered", icon: "arrow.right") { animate { c.tab = k } }) }
            out.append(PaletteItem(id: "send", title: "Send answers", detail: "\(c.answeredCount) of \(c.q.count) answered", icon: "paperplane") { _ = app.commandReturn(c) })
            out.append(PaletteItem(id: "back", title: "Send back…", detail: "Ask it differently", icon: "arrow.uturn.left") { if c.tab < c.q.count { c.q[c.tab].flagged = true }; animate { c.sendBackOpen = true } })
        }
        for c in store.ordered where c.id != store.selected { out.append(PaletteItem(id: c.id.uuidString, title: c.sessionName, detail: "\(c.repo) · \(c.live ? "waiting" : "closed")", icon: "tray") { store.selected = c.id }) }
        let l = LayoutState.shared
        out.append(PaletteItem(id: "zoom", title: l.zoomed ? "Exit chat zoom" : "Zoom the chat", detail: "Layout", icon: "arrow.up.left.and.arrow.down.right") { l.zoomed.toggle() })
        out.append(PaletteItem(id: "settings", title: "Settings", detail: "Labs, model, rules", icon: "gearshape") { app.openSettings() })
        for f in labFeatures { let on = Labs.shared.features.contains(f.id); out.append(PaletteItem(id: "lab." + f.id, title: (on ? "Turn off " : "Turn on ") + f.title, detail: "Lab", icon: "flask") { Labs.shared.set(f, !on) }) }
        for x in Lab.allCases { let on = Labs.on(x); out.append(PaletteItem(id: x.key, title: (on ? "Turn off " : "Turn on ") + x.title, detail: "Lab", icon: "flask") { Labs.shared.set(x, !on) }) }
        return out
    }
}

struct PaletteView: View {
    @ObservedObject var st: PaletteState
    var body: some View {
        if st.open {
            ZStack(alignment: .top) {
                Color.black.opacity(0.25).contentShape(Rectangle()).onTapGesture { st.close() }
                VStack(spacing: 0) {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass").foregroundColor(T.muted)
                        TextArea(text: Binding(get: { st.query }, set: { st.query = $0.replacingOccurrences(of: "\n", with: "") }), placeholder: "Go to, pick, send, switch a lab…", minHeight: 36, maxHeight: 36, key: "palette", autofocus: true)
                    }.padding(.horizontal, 14).padding(.vertical, 6)
                    Divider()
                    let list = st.shown
                    VStack(spacing: 2) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { k, i in
                            Button { st.at = k; st.runSelected() } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: i.icon).frame(width: 20)
                                    Text(i.title).lineLimit(1)
                                    Spacer(minLength: 10)
                                    Text(i.detail).font(.callout).opacity(0.7).lineLimit(1)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 8)
                                .foregroundColor(k == st.at ? .white : .primary)
                                .background(RoundedRectangle(cornerRadius: 7).fill(k == st.at ? T.accent : Color.clear)).contentShape(Rectangle())
                            }.buttonStyle(.plain).pointer()
                        }
                        if list.isEmpty { Text("Nothing matches.").foregroundColor(T.muted).padding(14) }
                    }.padding(8)
                }
                .frame(width: 580)
                .background(RoundedRectangle(cornerRadius: 12).fill(T.page).shadow(color: .black.opacity(0.25), radius: 24, y: 10))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.border))
                .padding(.top, 90)
            }.transition(.opacity)
        }
    }
}
