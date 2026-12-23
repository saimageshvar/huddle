import SwiftUI

/// Pane layout shared by every call: the split is remembered for the app, not per call (mock 8).
final class LayoutState: ObservableObject {
    static let shared = LayoutState()
    static let defaultRatio = 0.7
    static let questionMin: CGFloat = 320
    static let chatMin: CGFloat = 300
    static let strip: CGFloat = 48
    static let agentStrip: CGFloat = 48
    static let barHeight: CGFloat = 44
    /// How far past a pane's minimum the divider must be dragged, and released, before that pane collapses.
    static let collapseSlack: CGFloat = 120

    @Published var ratio: Double
    /// Which pane would collapse if the drag ended now: -1 question, 1 chat, 0 none.
    @Published var pendingCollapse = 0
    /// Divider x when the current drag began; unpublished so it never triggers a redraw.
    var dragStart: CGFloat?
    @Published var chatCollapsed = false
    @Published var questionCollapsed = false
    @Published var zoomed = false
    @Published var agentsOpen = UserDefaults.standard.bool(forKey: "agentsOpen") { didSet { UserDefaults.standard.set(agentsOpen, forKey: "agentsOpen") } }

    init() {
        let r = UserDefaults.standard.double(forKey: "split")
        ratio = r > 0 ? r : Self.defaultRatio
    }

    func save() { UserDefaults.standard.set(ratio, forKey: "split") }
    func reset() { ratio = Self.defaultRatio; chatCollapsed = false; questionCollapsed = false; save() }
}

/// Small flag object: this SDK's @State is a macro the Command Line Tools cannot expand.
final class Flag: ObservableObject {
    @Published var on = false
    init(_ on: Bool = false) { self.on = on }
}

/// The draggable divider between the question and the chat (mock 8): drag, double-click to reset.
struct SplitHandle: View {
    @ObservedObject var layout = LayoutState.shared
    let total: CGFloat
    @StateObject private var hover = Flag()

    var body: some View {
        ZStack {
            HStack(spacing: 0) { T.page; T.side }
            Rectangle().fill(T.accent).frame(width: 2).opacity(hover.on ? 1 : 0)
            if hover.on {
                Text("↔ Drag to resize · double-click resets").font(.system(size: 12)).lineLimit(1).fixedSize()
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .foregroundColor(T.onToast).background(RoundedRectangle(cornerRadius: 6).fill(T.toast))
                    .offset(y: 40).allowsHitTesting(false)
            }
        }
        .frame(width: 8).zIndex(1)
        .contentShape(Rectangle())
        .onHover { h in withAnimation(Motion.quick) { hover.on = h } }
        .pointer(.resizeLeftRight)
        .onTapGesture(count: 2) { layout.reset() }
        .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { v in drag(v.translation.width) }
            .onEnded { _ in end() })
        .accessibilityElement()
        .accessibilityLabel("Divider between question and chat")
        .accessibilityValue("\(Int(layout.ratio * 100)) percent question")
        .accessibilityAdjustableAction { d in nudge(d == .increment ? 0.02 : -0.02) }
        .accessibilityAction(named: "Reset") { layout.reset() }
    }

    /// Anchored to where the drag began, so the moving handle never feeds back into its own position.
    func drag(_ dx: CGFloat) {
        let lo = LayoutState.questionMin, hi = total - LayoutState.chatMin, slack = LayoutState.collapseSlack
        if layout.dragStart == nil { layout.dragStart = min(max(CGFloat(layout.ratio) * total, lo), hi) }
        let x = layout.dragStart! + dx
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            layout.ratio = Double(min(max(x, lo), hi) / total)
            let p = x < lo - slack ? -1 : x > hi + slack ? 1 : 0
            if p != layout.pendingCollapse { layout.pendingCollapse = p }
        }
    }

    /// A collapse puts the ratio back to where the drag began, so clicking the strip restores that width.
    func end() {
        let p = layout.pendingCollapse
        if p != 0, let start = layout.dragStart {
            layout.ratio = Double(start / total)
            animate { if p < 0 { layout.questionCollapsed = true } else { layout.chatCollapsed = true } }
        }
        layout.dragStart = nil
        layout.pendingCollapse = 0
        layout.save()
    }

    func nudge(_ d: Double) {
        let lo = Double(LayoutState.questionMin / total), hi = Double(1 - LayoutState.chatMin / total)
        layout.ratio = min(max(layout.ratio + d, lo), hi)
        layout.save()
    }
}

/// A collapsed pane's strip: click it, or drag it toward the pane's side, to bring the pane back.
struct PaneStrip: View {
    let icon: String
    let badge: String?
    let caption: String?
    /// +1 when dragging right reopens the pane (question strip on the left), -1 for the chat strip on the right.
    let opens: CGFloat
    let action: () -> Void
    @StateObject private var hover = Flag()
    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: opens > 0 ? "chevron.right" : "chevron.left").font(.system(size: 11, weight: .semibold))
                Image(systemName: icon)
                if let c = caption { Text(c).font(.system(size: 12, weight: .medium)) }
                if let b = badge {
                    Tag(text: b)
                }
                Spacer()
            }.padding(.top, 16).frame(width: LayoutState.strip).frame(maxHeight: .infinity)
            .foregroundColor(hover.on ? T.ink : T.muted)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).pointer().background(hover.on ? T.fill : T.side)
        .onHover { h in withAnimation(Motion.quick) { hover.on = h } }
        .help("Click to restore")
        .accessibilityLabel(opens > 0 ? "Restore the question pane" : "Restore the chat pane")
        .simultaneousGesture(DragGesture(minimumDistance: 8).onEnded { v in
            if v.translation.width * opens > 20 { action() }
        })
    }
}
