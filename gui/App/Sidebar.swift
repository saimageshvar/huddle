import SwiftUI

struct RootView: View {
    @ObservedObject var store: Store
    @ObservedObject var layout = LayoutState.shared
    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                if layout.zoomed { Rail(store: store) } else { Sidebar(store: store).frame(width: 250) }
                Divider()
                if let c = store.current {
                    DetailView(store: store, call: c).id(c.id)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "tray").font(.system(size: 34, weight: .light))
                        Text("Nothing waiting").font(.title3).fontWeight(.medium).foregroundColor(T.ink)
                        Text("Questions from your Claude sessions land here.")
                        Slot(.home(store))
                    }.foregroundColor(T.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            if let c = store.current { SendBackLayer(store: store, call: c); Slot(.window(store, c)).id(c.id) }
            Slot(.overlay(store))
        }.background(T.page)
    }
}

struct Sidebar: View {
    @ObservedObject var store: Store
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "tray")
                Text("INBOX").fontWeight(.medium)
                Spacer()
                Text("\(store.waiting)").font(.callout)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .overlay(Capsule().stroke(T.border))
            }.padding(.horizontal, 16).frame(height: LayoutState.barHeight)
            Slot(.inbox(store))
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(store.ordered) { c in InboxRow(store: store, call: c).transition(.opacity) }
                }.animation(Motion.quick, value: store.ordered.map(\.id))
                if !store.watches.isEmpty {
                    HStack { Image(systemName: "eye"); Text("WATCHING").fontWeight(.medium); Spacer() }.padding(16)
                    ForEach(store.watches) { w in WatchRow(store: store, w: w) }
                }
            }
            Divider()
            Button { (NSApp.delegate as? AppDelegate)?.openSettings() } label: {
                HStack(spacing: 8) { Image(systemName: "gearshape.fill"); Text("Settings"); Spacer() }
                    .padding(.horizontal, 10).padding(.vertical, 6).contentShape(Rectangle()).hoverTint(8)
            }.buttonStyle(.plain).pointer().help("Settings and Labs (⌘,)")
            .padding(.horizontal, 6).frame(height: LayoutState.barHeight)
        }.background(T.faint)
    }
}

struct InboxRow: View {
    @ObservedObject var store: Store
    @ObservedObject var call: CallModel
    var body: some View {
        let selected = store.selected == call.id
        let dead = !call.live
        HStack(spacing: 0) {
            Rectangle().fill(selected ? T.ink : Color.clear).frame(width: 3)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(call.sessionName).fontWeight(.semibold).lineLimit(1)
                        .foregroundColor(dead ? T.muted : T.ink)
                }
                Text(call.request.branch.isEmpty ? call.repo : "\(call.request.branch) · \(call.repo)")
                    .font(.callout).foregroundColor(T.muted).lineLimit(1)
                HStack(spacing: 4) {
                    Text(dead ? call.shortId + (call.state == .cancelled ? " · agent gave up" : " · read-only")
                              : "\(call.shortId) · \(call.answeredCount) of \(call.q.count) answered")
                        .font(.callout).foregroundColor(T.muted)
                    if dead {
                        Text("·").foregroundColor(T.muted)
                        LinkButton(title: "Dismiss") { store.dismiss(call) }
                    }
                    Spacer(minLength: 4)
                    trailing
                }
                Slot(.inboxRow(store, call))
            }.padding(.horizontal, 12).padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(selected ? T.ink.opacity(0.09) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture { store.selected = call.id }.pointer()
    }

    @ViewBuilder var trailing: some View {
        switch call.state {
        case .cancelled: Text("Cancelled").font(.callout).foregroundColor(T.muted)
        default:
            if call.late { Text("Also in Claude Code").font(.callout).foregroundColor(T.muted) }
        }
    }
}
