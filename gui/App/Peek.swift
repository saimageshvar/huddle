import Combine
import SwiftUI

/// Long results open here, never between the options: beside the question in place of the chat, or in the middle over everything.
final class PeekState: LabState {
    /// The id of the lab whose result is open, by question.
    @Published var side: [Int: String] = [:]
    @Published var centre: [Int: String] = [:]
    private var watch: AnyCancellable?

    init() {
        watch = Labs.shared.$features.sink { [weak self] on in
            guard let self else { return }
            if self.side.values.contains(where: { !on.contains($0) }) { self.side = self.side.filter { on.contains($0.value) } }
            if self.centre.values.contains(where: { !on.contains($0) }) { self.centre = self.centre.filter { on.contains($0.value) } }
        }
    }
}

extension CallModel {
    var peek: PeekState { lab(PeekState.self) }

    func openPeek(_ i: Int, _ lab: String, centre: Bool = false) {
        let l = LayoutState.shared
        withAnimation(Motion.quick) {
            if centre { peek.centre[i] = lab } else { peek.side[i] = lab; l.chatCollapsed = false }
        }
    }

    func closePeek(_ i: Int) { withAnimation(Motion.quick) { peek.side[i] = nil; peek.centre[i] = nil } }

    /// Closes what is open on this question; false when nothing was. For Esc.
    func escapePeek() -> Bool {
        guard peek.side[tab] != nil || peek.centre[tab] != nil else { return false }
        if peek.centre[tab] != nil { withAnimation(Motion.quick) { peek.centre[tab] = nil } } else { closePeek(tab) }
        return true
    }
}

private func peekView(_ call: CallModel, _ i: Int, _ id: String?) -> AnyView? {
    guard let id else { return nil }
    return Labs.shared.active.first { $0.id == id }?.view(.peek(call, i))
}

/// The assistant, or the open result in its place. Going back brings the chat as it was.
struct SidePane: View {
    @ObservedObject var call: CallModel
    @ObservedObject var peek: PeekState
    @ObservedObject var labs = Labs.shared
    let i: Int
    var zoomed = false
    init(call: CallModel, i: Int, zoomed: Bool = false) { self.call = call; self.i = i; self.zoomed = zoomed; peek = call.peek }

    var body: some View {
        if let v = peekView(call, i, peek.side[i]) {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Button { call.closePeek(i) } label: {
                        HStack(spacing: 8) { Image(systemName: "arrow.left").foregroundColor(T.muted); Text("Back to the assistant").foregroundColor(T.ink) }
                            .font(.system(size: 13, weight: .medium)).lineLimit(1).contentShape(Rectangle())
                    }.buttonStyle(.plain).pointer()
                    Spacer(minLength: 8)
                    IconButton(icon: "xmark", help: "Close (Esc)", size: 12) { call.closePeek(i) }
                }.padding(.leading, 16).padding(.trailing, 10).frame(height: LayoutState.barHeight)
                GeometryReader { geo in
                    ScrollView {
                        v.frame(maxWidth: zoomed ? 620 : .infinity, minHeight: max(0, geo.size.height - 22), alignment: .topLeading)
                            .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 16).frame(maxWidth: .infinity)
                    }
                }.id(peek.side[i])
            }.background(T.side).transition(.opacity)
        } else {
            ChatPane(call: call, i: i, zoomed: zoomed)
        }
    }
}

/// A dialog in the middle of the window; a click outside or Esc closes it.
struct CentreFrame<C: View>: View {
    var title: String
    var width: CGFloat = 860
    let onClose: () -> Void
    @ViewBuilder var content: C
    var body: some View {
        GeometryReader { geo in
            ZStack {
                T.dim.onTapGesture(perform: onClose)
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(title).font(.system(size: 20, weight: .bold)).foregroundColor(T.ink)
                        Spacer()
                        IconButton(icon: "xmark", help: "Close (Esc)", action: onClose)
                    }
                    content
                }
                .padding(.horizontal, 26).padding(.vertical, 22)
                .frame(width: min(width, geo.size.width - 48)).frame(maxHeight: geo.size.height - 48).fixedSize(horizontal: false, vertical: true)
                .background(RoundedRectangle(cornerRadius: 12).fill(T.pop).floating())
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct CentrePeek: View {
    @ObservedObject var call: CallModel
    @ObservedObject var peek: PeekState
    @ObservedObject var labs = Labs.shared
    let i: Int
    init(call: CallModel, i: Int) { self.call = call; self.i = i; peek = call.peek }
    var body: some View {
        if let id = peek.centre[i], let v = peekView(call, i, id) {
            CentreFrame(title: labs.active.first { $0.id == id }?.peekTitle ?? "", onClose: { withAnimation(Motion.quick) { peek.centre[i] = nil } }) { v }
                .transition(.opacity)
        }
    }
}

/// The heading of a side peek.
struct PeekTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).type(.peek).foregroundColor(T.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(T.line).frame(height: 1) }
}

/// What went wrong, or that nothing turned up, with a way to look again.
struct PeekRetry: View {
    let text: String
    let title: String
    let live: Bool
    let action: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text).type(.small).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
            if live { LinkButton(title: title, action: action) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct BelowAnotherKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Set when one lab's result stands under another's in the same peek.
    var belowAnother: Bool { get { self[BelowAnotherKey.self] } set { self[BelowAnotherKey.self] = newValue } }
}
