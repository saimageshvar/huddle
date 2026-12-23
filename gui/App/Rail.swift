import SwiftUI

/// Which colour an agent's tile has; set once, so it stays while the agent is there.
final class TileTint: LabState {
    static let all: [Tint] = [.blue, .orange, .green, .purple, .pink, .yellow, .gray, .red]
    var index: Int?
}

extension Store {
    /// The least used colour goes to a new agent, so the first eight differ.
    func tint(_ c: CallModel) -> Tint {
        for n in calls + [c] where n.lab(TileTint.self).index == nil {
            let used = calls.compactMap { $0.lab(TileTint.self).index }
            n.lab(TileTint.self).index = TileTint.all.indices.min { a, b in
                let x = used.filter { $0 == a }.count, y = used.filter { $0 == b }.count
                return (x, a) < (y, b)
            }
        }
        return TileTint.all[c.lab(TileTint.self).index ?? 0]
    }
}

/// The first letters of the first two words, or the first two letters of a single word.
func tileLetters(_ title: String) -> String {
    let words = title.split { !$0.isLetter && !$0.isNumber }
    guard let a = words.first else { return "?" }
    return (words.count > 1 ? String(a.prefix(1)) + words[1].prefix(1) : String(a.prefix(2))).uppercased()
}

extension CallModel {
    /// Title, branch and which session, one per line.
    var tip: String {
        let place = [request.branch, repo, shortId].filter { !$0.isEmpty }.joined(separator: " · ")
        return [sessionName, place, status].joined(separator: "\n")
    }

    var status: String {
        state == .cancelled ? "The agent gave up" : !live ? "Read-only" : "\(answeredCount) of \(q.count) answered"
    }

    var dimmed: Bool { !live || silenced }
}

func openSettingsWindow() { (NSApp.delegate as? AppDelegate)?.openSettings() }

struct TileFace: View {
    let call: CallModel
    let tint: Tint
    var size: CGFloat = 30
    var body: some View {
        Text(tileLetters(call.sessionName)).font(.system(size: 11, weight: .bold)).lineLimit(1).fixedSize().foregroundColor(tint.fg)
            .frame(width: size, height: size).background(RoundedRectangle(cornerRadius: 6).fill(tint.bg))
    }
}

private struct RailScroll: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value += nextValue() }
}

final class RailState: ObservableObject { @Published var below = 0 }

/// The agents folded to a strip of one tile each; how the window starts.
struct Rail: View {
    @ObservedObject var store: Store
    @ObservedObject var layout = LayoutState.shared
    @StateObject private var state = RailState()
    static let pitch: CGFloat = 50

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if !store.calls.isEmpty { IconButton(icon: "sidebar.left", help: "Open the agents", size: 14) { animate { layout.agentsOpen = true } } }
            }.frame(height: LayoutState.barHeight)
            tiles
            IconButton(icon: "gearshape", help: "Settings and Labs (⌘,)", size: 14, action: openSettingsWindow).frame(height: LayoutState.barHeight)
        }.frame(width: LayoutState.agentStrip).background(T.side)
    }

    var tiles: some View {
        GeometryReader { geo in
            let calls = store.ordered
            let over = CGFloat(calls.count) * Self.pitch > geo.size.height
            let room = geo.size.height - (over ? 22 : 0)
            ScrollViewReader { scroll in
                VStack(spacing: 0) {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            ForEach(calls) { c in Tile(store: store, call: c).frame(height: Self.pitch).id(c.id).transition(.opacity) }
                        }
                        .frame(maxWidth: .infinity)
                        .animation(Motion.quick, value: calls.map(\.id))
                        .background(GeometryReader { g in Color.clear.preference(key: RailScroll.self, value: g.frame(in: .named("rail")).maxY) })
                    }.frame(height: max(0, room)).coordinateSpace(name: "rail")
                    if over {
                        Button { if let l = calls.last { withAnimation(Motion.quick) { scroll.scrollTo(l.id, anchor: .bottom) } } } label: {
                            Text(state.below > 0 ? "+\(state.below)" : "").font(.system(size: 11, weight: .medium)).foregroundColor(T.muted)
                                .frame(maxWidth: .infinity).frame(height: 22).contentShape(Rectangle())
                        }.buttonStyle(.plain).pointer(active: state.below > 0).disabled(state.below == 0)
                            .help("More agents below").accessibilityLabel("\(state.below) more agents below").accessibilityHidden(state.below == 0)
                    }
                }
                .onPreferenceChange(RailScroll.self) { bottom in
                    let n = max(0, Int(((bottom - room) / Self.pitch).rounded(.up)))
                    if n != state.below { state.below = n }
                }
                .onChange(of: store.selected) { id in if over, let id { withAnimation(Motion.quick) { scroll.scrollTo(id) } } }
                .onAppear { if over, let id = store.selected { scroll.scrollTo(id) } }
            }
        }
    }
}

struct Tile: View {
    @ObservedObject var store: Store
    @ObservedObject var call: CallModel
    var body: some View {
        let selected = store.selected == call.id
        Button { store.selected = call.id } label: {
            VStack(spacing: 4) {
                TileFace(call: call, tint: store.tint(call))
                HStack(spacing: call.q.count > 6 ? 1 : 2) {
                    ForEach(call.q.indices, id: \.self) { i in
                        Capsule().fill(call.answered(i) ? T.done : T.knob.opacity(0.5)).frame(maxWidth: .infinity)
                    }
                }.frame(width: 28, height: 3)
            }
            .opacity(call.dimmed ? 0.45 : 1)
            .frame(width: 40, height: 48)
            .background(RoundedRectangle(cornerRadius: 8).fill(selected ? T.fill : Color.clear))
            .contentShape(Rectangle()).hoverTint(8)
        }.buttonStyle(.plain).pointer().help(call.tip)
            .accessibilityLabel("\(call.sessionName), \(call.live && call.silenced ? "snoozed, " : "")\(call.status)")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
