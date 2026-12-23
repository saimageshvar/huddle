import SwiftUI

struct RootView: View {
    @ObservedObject var store: Store
    @ObservedObject var layout = LayoutState.shared
    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                if layout.agentsOpen { Sidebar(store: store).frame(width: Sidebar.width) } else { Rail(store: store) }
                if let c = store.current { DetailView(store: store, call: c).id(c.id) } else { NothingWaiting() }
            }
            if let c = store.current {
                CentrePeek(call: c).id(c.id)
                SendBackLayer(store: store, call: c)
            }
        }.background(T.page).type(.body).foregroundColor(T.ink)
    }
}

struct NothingWaiting: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray").font(.system(size: 25)).foregroundColor(T.muted).padding(.bottom, 4)
            Text("Nothing waiting").type(.peek).foregroundColor(T.ink)
            Text("Questions from your agents land here.").type(.body).foregroundColor(T.muted)
        }.multilineTextAlignment(.center).padding(16).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

enum AgentGroup: String, CaseIterable {
    case waiting = "Waiting", snoozed = "Snoozed", closed = "Closed"

    func holds(_ c: CallModel) -> Bool {
        switch self {
        case .waiting: return c.live && !c.silenced
        case .snoozed: return c.live && c.silenced
        case .closed: return !c.live
        }
    }

    func calls(_ store: Store) -> [CallModel] { store.ordered.filter(holds) }
}

/// The agents opened: names, how far each one is, and the way back for the ones put aside.
struct Sidebar: View {
    @ObservedObject var store: Store
    static let width: CGFloat = 236
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Agents").font(.system(size: 13, weight: .semibold))
                Spacer()
                IconButton(icon: "sidebar.left", help: "Fold the agents", size: 14) { animate { LayoutState.shared.agentsOpen = false } }
            }.padding(.leading, 14).padding(.trailing, 9).frame(height: LayoutState.barHeight)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(AgentGroup.allCases, id: \.self) { g in
                        let calls = g.calls(store)
                        if !calls.isEmpty {
                            Text(g.rawValue).font(.system(size: 12, weight: .medium)).foregroundColor(T.muted)
                                .frame(height: 16).padding(.leading, 8).padding(.top, 12).padding(.bottom, 4)
                                .accessibilityLabel("\(g.rawValue), \(calls.count)").accessibilityAddTraits(.isHeader)
                            ForEach(calls) { c in InboxRow(store: store, call: c).transition(.opacity) }
                        }
                    }
                }.padding(.horizontal, 6).padding(.bottom, 8)
                    .animation(Motion.quick, value: AgentGroup.allCases.map { $0.calls(store).map(\.id) })
            }
            Button(action: openSettingsWindow) {
                HStack(spacing: 8) { Image(systemName: "gearshape").font(.system(size: 14, weight: .medium)); Text("Settings").font(.system(size: 13, weight: .medium)); Spacer() }
                    .foregroundColor(T.muted).padding(.horizontal, 8).frame(height: 32).contentShape(Rectangle()).hoverTint(6)
            }.buttonStyle(.plain).pointer().help("Settings and Labs (⌘,)")
            .padding(.horizontal, 6).frame(height: 50)
        }.background(T.side)
    }
}

struct InboxRow: View {
    @ObservedObject var store: Store
    @ObservedObject var call: CallModel
    var body: some View {
        let selected = store.selected == call.id
        let aside = call.live && call.silenced
        HStack(spacing: 10) {
            TileFace(call: call, tint: store.tint(call), size: 28).opacity(call.dimmed ? 0.6 : 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(call.sessionName).font(.system(size: 13, weight: .medium)).lineLimit(1).foregroundColor(call.live ? T.ink : T.muted)
                    .padding(.trailing, aside ? SnoozeLine.wakeRoom : 0)
                if aside { Slot(.inboxRow(store, call)) } else { meta(call.status) }
                if call.live && call.late { meta("Also in Claude Code") }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if !call.live { LinkButton(title: "Dismiss") { store.dismiss(call) }.fixedSize() }
        }
        .padding(.horizontal, 8).padding(.vertical, 6).frame(minHeight: 48)
        .background(RoundedRectangle(cornerRadius: 8).fill(selected ? T.fill : Color.clear))
        .contentShape(Rectangle()).hoverTint(8)
        .onTapGesture { store.selected = call.id }.pointer()
        .help(call.tip)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(call.sessionName), \(call.status)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction { store.selected = call.id }
    }

    func meta(_ s: String) -> some View { Text(s).font(.system(size: 11)).foregroundColor(T.muted).lineLimit(1) }
}
