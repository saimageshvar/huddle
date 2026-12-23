import SwiftUI

/// The agents folded to a strip of one tile per call; how the window starts.
struct Rail: View {
    @ObservedObject var store: Store
    @ObservedObject var layout = LayoutState.shared
    var body: some View {
        VStack(spacing: 10) {
            Button { animate { layout.agentsOpen = true } } label: {
                Image(systemName: "sidebar.left").foregroundColor(T.muted).frame(width: 40, height: 40).contentShape(Rectangle())
            }.buttonStyle(.plain).pointer().help("Open the agents")
            ForEach(store.ordered) { c in Tile(store: store, call: c) }
            Spacer()
        }.padding(.top, 14).frame(width: LayoutState.agentStrip).background(T.side)
    }
}

struct Tile: View {
    @ObservedObject var store: Store
    @ObservedObject var call: CallModel
    @StateObject private var hover = Flag()
    var body: some View {
        let selected = store.selected == call.id
        VStack(spacing: 2) {
            Text(String(call.sessionName.prefix(2)).capitalized).font(.title3.bold())
            if !call.live {
                Text("Cancelled").font(.system(size: 10))
            }
        }
        .frame(width: 40, height: 44)
        .foregroundColor(call.live ? T.ink : T.muted)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .stroke(selected ? T.ink : T.border, style: StrokeStyle(lineWidth: selected ? 2 : 1, dash: call.live ? [] : [4, 3])))
        .contentShape(Rectangle())
        .onTapGesture { store.selected = call.id }.pointer()
        .onHover { hover.on = $0 }
        .overlay(alignment: .topLeading) {
            if hover.on {
                VStack(alignment: .leading, spacing: 2) {
                    Text(call.sessionName).fontWeight(.semibold)
                    Text(call.request.branch.isEmpty ? "\(call.repo) · \(call.shortId)" : "\(call.repo) · \(call.request.branch) · \(call.shortId)")
                }
                .font(.callout).padding(10).fixedSize()
                .foregroundColor(.white).background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.88)))
                .offset(x: 56, y: 0).allowsHitTesting(false).zIndex(10)
            }
        }
    }
}
