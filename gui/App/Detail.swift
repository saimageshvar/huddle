import SwiftUI

struct DetailView: View {
    @ObservedObject var store: Store
    @ObservedObject var call: CallModel
    @ObservedObject var layout = LayoutState.shared

    var inQuestion: Bool { call.tab < call.q.count }

    var body: some View {
        ZStack {
            if !inQuestion { review } else if layout.zoomed { zoomBody } else { SplitPane(store: store, call: call, i: call.tab) }
            if let big = call.bigImage, let img = NSImage(contentsOfFile: big) {
                ZStack {
                    T.dim.onTapGesture { call.bigImage = nil }
                    VStack(spacing: 12) {
                        Image(nsImage: img).resizable().scaledToFit().frame(maxWidth: 760, maxHeight: 520)
                        PrimaryButton(title: "Close") { call.bigImage = nil }
                    }.padding(16).background(RoundedRectangle(cornerRadius: 12).fill(T.pop).floating()).padding(24)
                }
            }
            if let f = call.flash {
                VStack { Spacer(); Toast(text: f).padding(.horizontal, 16).padding(.bottom, 100) }
                    .transition(.opacity)
                    .onAppear { NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: f]) }
            }
        }
        .animation(Motion.quick, value: call.flash)
    }

    var header: some View { QuestionHeader(store: store, call: call) }

    var review: some View {
        VStack(spacing: 0) {
            header
            QuestionTabs(call: call)
            ClosedNotice(call: call).padding(.horizontal, 16).padding(.top, 8)
            ReviewView(call: call).disabled(!call.live)
            ReviewBar(store: store, call: call)
        }
    }

    /// The chat takes most of the window; the question keeps a narrow column.
    var zoomBody: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                ZoomHeader(store: store, call: call)
                ClosedNotice(call: call).padding(.horizontal, 8).padding(.bottom, 4)
                QuestionView(call: call, i: call.tab, compact: true, zoomed: true).id(call.tab).clipped()
                ZoomNote(store: store, call: call, i: call.tab).id(call.tab)
            }.frame(width: 330)
            SidePane(call: call, i: call.tab, zoomed: true).id(call.tab).frame(maxWidth: .infinity)
        }
        .onAppear { call.startBrief() }
    }
}

extension Store {
    func dismissQuestion(_ c: CallModel) { respond(c, Response(kind: "dismiss", answers: nil, annotations: nil, reason: nil)) }
}

extension CallModel {
    func openSendBack() {
        if tab < q.count { q[tab].flagged = true }
        animate { sendBackOpen = true }
    }
}

private struct IconsOnlyKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Set where there is no room for words beside the icons.
    var iconsOnly: Bool { get { self[IconsOnlyKey.self] } set { self[IconsOnlyKey.self] = newValue } }
}

struct HeaderButton: View {
    let title: String
    let icon: String
    var help = ""
    let action: () -> Void
    @Environment(\.iconsOnly) private var iconsOnly
    var body: some View {
        if iconsOnly { IconButton(icon: icon, help: help.isEmpty ? title : "\(title): \(help)", action: action) }
        else { TextButton(title: title, icon: icon, action: action).fixedSize().help(help) }
    }
}

struct QuestionHeader: View {
    @ObservedObject var store: Store
    @ObservedObject var call: CallModel

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(spacing: 6)
            row(spacing: 0).environment(\.iconsOnly, true)
        }.padding(.leading, 28).padding(.trailing, 22).frame(height: LayoutState.barHeight)
    }

    func row(spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            Text(call.sessionName).font(.system(size: 13, weight: .medium)).foregroundColor(T.ink).lineLimit(1)
                .frame(minWidth: 0, idealWidth: 150, maxWidth: .infinity, alignment: .leading).padding(.trailing, 6)
                .help([call.sessionName, call.request.branch, call.shortId].filter { !$0.isEmpty }.joined(separator: "\n"))
            Slot(.header(store, call))
            if call.live { LeaveButtons(store: store, call: call) }
        }
    }
}

struct LeaveButtons: View {
    let store: Store
    let call: CallModel
    var body: some View {
        HeaderButton(title: "Dismiss", icon: "xmark", help: "Drop the question so you can talk first (Esc twice)") { store.dismissQuestion(call) }
        HeaderButton(title: "Send back", icon: "arrow.uturn.left", help: "Say what is wrong with the question") { call.openSendBack() }
    }
}

struct ZoomHeader: View {
    let store: Store
    @ObservedObject var call: CallModel
    var body: some View {
        HStack(spacing: 0) {
            Menu {
                ForEach(call.q.indices, id: \.self) { i in
                    Button { animate { call.tab = i } } label: { Label("\(i + 1). \(call.header(i))", systemImage: call.answered(i) ? "checkmark.circle" : "circle") }
                        .accessibilityLabel("Question \(i + 1), \(call.header(i)), \(call.answered(i) ? "answered" : "unanswered")")
                }
                if !call.single { Button("Review") { animate { call.tab = call.q.count } } }
            } label: { Text("Question \(call.tab + 1) of \(call.q.count)").type(.meta).foregroundColor(T.muted).contentShape(Rectangle()) }
                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().pointer().help("Go to another question")
            Spacer(minLength: 4)
            if call.live { LeaveButtons(store: store, call: call).environment(\.iconsOnly, true) }
            if !call.single {
                LinkButton(title: call.tab + 1 < call.q.count ? "Next question" : "Review") { call.advance() }.fixedSize().help("Return").padding(.leading, 8)
            }
        }.padding(.horizontal, 18).frame(height: LayoutState.barHeight)
    }
}

struct ClosedNotice: View {
    @ObservedObject var call: CallModel
    var body: some View {
        if !call.live {
            Callout(tint: .gray, icon: "lock") {
                Text(call.state == .cancelled ? "The agent closed this question. Read-only; dismiss it from the inbox when you are done."
                     : "This question is closed. Read-only; dismiss it from the inbox when you are done.")
            }
        }
    }
}

struct QuestionTabs: View {
    @ObservedObject var call: CallModel
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 2) { tabs(short: false) }
            if call.q.count <= 5 { HStack(spacing: 0) { tabs(short: true) } } else { FlowRow(spacing: 0) { tabs(short: true) } }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.vertical, 2)
    }

    @ViewBuilder func tabs(short: Bool) -> some View {
        ForEach(call.q.indices, id: \.self) { i in
            let open = call.tab == i, note = !call.q[i].note.isEmpty
            let warn = call.visibleWarnings.contains { $0.w.q == i }
            TabButton(selected: open, label: short && !open ? "\(i + 1)" : call.header(i), answered: call.answered(i), warn: warn, note: note && !open, tight: short) { animate { call.tab = i } }
                .help(call.header(i) + (note ? " · has a note" : ""))
                .accessibilityLabel("\(call.header(i)), \(call.answered(i) ? "answered" : "unanswered")\(warn ? ", has a warning" : "")\(note ? ", has a note" : "")")
        }
        if !call.single { TabButton(selected: call.tab == call.q.count, label: "Review", tight: short) { animate { call.tab = call.q.count } }.layoutPriority(1) }
    }
}

struct TabButton: View {
    let selected: Bool
    let label: String
    var answered: Bool? = nil
    var warn = false
    var note = false
    var tight = false
    let action: () -> Void
    @StateObject private var hover = Flag()
    var body: some View {
        Button(action: action) {
            HStack(spacing: tight ? 4 : 6) {
                if tight && warn {
                    Image(systemName: "exclamationmark.triangle").font(.system(size: 12, weight: .semibold)).foregroundColor(T.warn)
                } else if let a = answered {
                    Image(systemName: a ? "checkmark.circle" : "circle").font(.system(size: 13, weight: .semibold)).foregroundColor(a ? T.done : T.knob)
                        .contentTransition(.symbolEffect(.replace))
                }
                Text(label).font(.system(size: 13, weight: selected ? .semibold : .medium)).foregroundColor(selected ? T.ink : T.muted).lineLimit(1).fixedSize(horizontal: tight && !(selected && answered != nil), vertical: false)
                if warn && !tight { Image(systemName: "exclamationmark.triangle").font(.system(size: 12, weight: .semibold)).foregroundColor(T.warn).transition(.opacity) }
                if note && !tight { Image(systemName: "square.and.pencil").font(.system(size: 10, weight: .medium)).foregroundColor(T.muted) }
            }
            .overlay(alignment: .topTrailing) { if note && tight { Circle().fill(T.muted).frame(width: 4, height: 4).offset(x: 4, y: -1) } }
            .padding(.horizontal, tight ? 7 : 10).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 6).fill(selected ? T.fill : hover.on ? T.side : Color.clear))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).pointer()
        .onHover { h in withAnimation(Motion.quick) { hover.on = h } }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The question with everything it needs, top to bottom of the window; the chat or a peek stands beside it.
struct QuestionColumn: View {
    let store: Store
    @ObservedObject var call: CallModel
    let i: Int
    let width: CGFloat
    static let narrow: CGFloat = 420
    @StateObject private var tall = Length(760)
    var body: some View {
        VStack(spacing: 0) {
            QuestionHeader(store: store, call: call)
            QuestionTabs(call: call)
            ClosedNotice(call: call).padding(.horizontal, width < Self.narrow ? 8 : 16).padding(.top, 8)
            QuestionView(call: call, i: i, compact: width < Self.narrow).id(i).clipped()
            BottomBar(store: store, call: call, i: i, width: width, tall: tall.value).id(i)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall.value = $0 }
    }
}

final class Length: ObservableObject {
    @Published var value: CGFloat
    init(_ v: CGFloat) { value = v }
}

/// Question and side pane, with the draggable divider and the strip a folded pane leaves.
struct SplitPane: View {
    let store: Store
    @ObservedObject var call: CallModel
    let i: Int
    @ObservedObject var layout = LayoutState.shared

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            HStack(spacing: 0) {
                if layout.questionCollapsed {
                    PaneStrip(icon: call.answered(i) ? "checkmark.circle" : "circle", badge: call.answered(i) ? "\(call.answeredCount) of \(call.q.count)" : nil,
                              caption: "Q\(i + 1)", opens: 1) { animate { layout.questionCollapsed = false } }
                    SidePane(call: call, i: i).id(i)
                } else if layout.chatCollapsed {
                    QuestionColumn(store: store, call: call, i: i, width: w - LayoutState.strip)
                    PaneStrip(icon: "bubble.left", badge: call.unread > 0 ? "\(call.unread) new" : nil, caption: nil, opens: -1) {
                        animate { layout.chatCollapsed = false }; call.unread = 0
                    }
                } else {
                    let q = min(max(w * CGFloat(layout.ratio), LayoutState.questionMin), w - LayoutState.chatMin)
                    QuestionColumn(store: store, call: call, i: i, width: q).frame(width: q)
                        .opacity(layout.pendingCollapse == -1 ? 0.35 : 1)
                    SplitHandle(total: w).padding(.horizontal, -4).zIndex(1)
                    SidePane(call: call, i: i).id(i)
                        .opacity(layout.pendingCollapse == 1 ? 0.35 : 1)
                }
            }.coordinateSpace(name: "split")
        }
    }
}

/// Lab buttons, then the note with How sure, Draft and the one solid button in it; never scrolls.
struct BottomBar: View {
    let store: Store
    @ObservedObject var call: CallModel
    let i: Int
    let width: CGFloat
    /// The height of the whole column, which the note may take a part of.
    var tall: CGFloat = 760
    var body: some View {
        let narrow = width < QuestionColumn.narrow
        VStack(alignment: .leading, spacing: 8) {
            LabToolRow(call: call, i: i).padding(.leading, 4)
            NoteBox(call: call, i: i, column: tall, next: NextButton(store: store, call: call, small: true))
        }.padding(.horizontal, narrow ? 8 : 16).padding(.top, 8).padding(.bottom, 16)
    }
}

struct NextButton: View {
    let store: Store
    @ObservedObject var call: CallModel
    var small = false
    var body: some View {
        if call.single {
            PrimaryButton(title: call.answeredCount > 0 ? "Send answer" : "Send without answering", enabled: call.live, large: !small) { store.respond(call, call.answerResponse()) }
                .fixedSize().help("Return, or ⌘↩ from anywhere")
        } else {
            PrimaryButton(title: call.tab + 1 < call.q.count ? "Next" : "Review", large: !small) { call.advance() }.fixedSize().help("Return")
        }
    }
}

struct ReviewBar: View {
    let store: Store
    @ObservedObject var call: CallModel
    var body: some View {
        HStack(spacing: 8) {
            if call.skippedCount > 0 {
                Image(systemName: "exclamationmark.triangle").font(.system(size: 13, weight: .medium)).foregroundColor(T.warn)
                Text("\(call.skippedCount) question\(call.skippedCount == 1 ? "" : "s") skipped. You can still send.").type(.meta).foregroundColor(T.muted)
            } else {
                Text("\(call.answeredCount) of \(call.q.count) answered").type(.meta).foregroundColor(T.muted)
            }
            Spacer(minLength: 8)
            TextButton(title: "Back") { animate { call.tab = call.q.count - 1 } }.fixedSize()
            PrimaryButton(title: "Send answers", enabled: call.live) { store.respond(call, call.answerResponse()) }.fixedSize()
        }.padding(.horizontal, 28).padding(.top, 8).padding(.bottom, 16)
    }
}

struct ZoomNote: View {
    let store: Store
    @ObservedObject var call: CallModel
    let i: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack { Text("Note").type(.meta).foregroundColor(T.muted); Spacer(); Slot(.note(call, i)).disabled(!call.live) }.frame(height: 22)
            NoteBox(call: call, i: i, plain: true)
            if call.single { NextButton(store: store, call: call).frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 4) }
        }.padding(.horizontal, 18).padding(.top, 8).padding(.bottom, call.single ? 16 : 8)
    }
}

struct QuestionView: View {
    @ObservedObject var call: CallModel
    let i: Int
    var compact = false
    /// Beside the bigger chat: titles only.
    var zoomed = false

    var question: Question { call.request.questions[i] }
    var multi: Bool { question.multiSelect ?? false }

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                FilledStack(spacing: 10) {
                    heading(geo.size.width).padding(.horizontal, 12)
                    if !zoomed { BriefCard(call: call, i: i) }
                    VStack(spacing: zoomed ? 8 : 2) {
                        ForEach(question.options.indices, id: \.self) { oi in
                            OptionCard(call: call, i: i, oi: oi, compact: compact, zoomed: zoomed, maxPreview: geo.size.height * 0.4)
                        }
                        OtherCard(call: call, i: i)
                    }.opacity(call.live ? 1 : 0.5)
                    WarningList(call: call, i: i)
                    GhostNoteView(call: call, i: i)
                }
                .disabled(!call.live)
                .padding(.horizontal, compact ? 8 : 16).padding(.top, zoomed ? 5 : geo.size.width < 700 ? 12 : 16).padding(.bottom, 8)
                .frame(maxWidth: 960, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear { call.keyHandlers[i] = handleKey }
    }

    func heading(_ width: CGFloat) -> some View {
        let parts = call.shown(i).question.split(separator: "\n", maxSplits: 1).map(String.init)
        return VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: width < 700 ? 4 : 6) {
                Text(inlineMarkdown(parts.first ?? "")).type(compact ? .narrow : width < 700 ? .peek : .page).fixedSize(horizontal: false, vertical: true)
                if parts.count > 1, !zoomed { MarkdownView(text: parts[1].trimmingCharacters(in: .whitespacesAndNewlines)) }
            }
            if !zoomed {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { meta }
                    FlowRow(spacing: 8) { meta }
                }
            }
        }
    }

    @ViewBuilder var meta: some View {
        Text(multi ? "Choose any · \(call.q[i].picked.count) picked" : "Choose one").type(.meta).foregroundColor(T.muted)
        Slot(.question(call, i))
        LinkButton(title: "Clear answer") { animate { call.clear(i) } }
    }

    /// 1-9 pick a choice by number; Up/Down move the focus ring (and open that choice's preview); Space ticks or clears the focused choice.
    func handleKey(_ k: String) -> Bool {
        let n = question.options.count + 1
        switch k {
        case "preview":
            guard let f = call.kbFocus[i] ?? call.q[i].picked.first, f < question.options.count, question.options[f].preview != nil else { return false }
            animate { call.q[i].previewOpen = call.q[i].previewOpen == f ? nil : f }
            return true
        case "up", "down":
            let cur = call.kbFocus[i] ?? call.q[i].picked.first ?? -1
            if k == "down" && cur >= n - 1 { call.kbFocus[i] = nil; return false }
            let next = min(max(cur + (k == "down" ? 1 : -1), 0), n - 1)
            animate { call.q[i].previewOpen = next < question.options.count && question.options[next].preview != nil ? next : nil }
            call.kbFocus[i] = next
            return true
        case _ where k.hasPrefix("pick:"):
            guard let oi = Int(k.dropFirst(5)), oi < n else { return false }
            call.kbFocus[i] = oi
            animate { call.select(i, oi) }
            if oi == call.otherIndex(i) && call.q[i].picked.contains(oi) { focusField("q\(i).other") }
            return true
        case "space":
            guard let f = call.kbFocus[i] else { return false }
            animate {
                if !multi && call.q[i].picked.contains(f) { call.clear(i) } else { call.select(i, f) }
            }
            if f == call.otherIndex(i) && call.q[i].picked.contains(f) { focusField("q\(i).other") }
            return true
        default: return false
        }
    }
}

/// A column that leaves no gap around a part with nothing to show.
struct FilledStack: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) }.filter { $0.height > 0 }
        return CGSize(width: proposal.width ?? sizes.map(\.width).max() ?? 0, height: sizes.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, sizes.count - 1)))
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = b.minY
        for s in subviews {
            let p = ProposedViewSize(width: b.width, height: nil), h = s.sizeThatFits(p).height
            s.place(at: CGPoint(x: b.minX, y: y), proposal: p)
            if h > 0 { y += h + spacing }
        }
    }
}

func cleanLabel(_ s: String) -> (String, Bool) {
    for tag in [" (Recommended)", " (recommended)"] where s.hasSuffix(tag) {
        return (String(s.dropLast(tag.count)), true)
    }
    return (s, false)
}

/// Number, mark and content of one row, with the fills every option state shares.
struct OptionRow<C: View>: View {
    let n: Int
    let on: Bool
    let multi: Bool
    let focused: Bool
    let name: String
    let recommended: Bool
    let pick: () -> Void
    @ObservedObject var hover: Flag
    @ViewBuilder var content: C

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Text(n <= 9 ? "\(n)" : "").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundColor(T.muted)
                .frame(width: 10, height: 21, alignment: .leading).accessibilityHidden(true)
            Button(action: pick) { Marker(on: on, multi: multi).frame(height: 21) }.buttonStyle(.plain).pointer().padding(.leading, 10).padding(.trailing, 11)
                .accessibilityLabel("\(n). \(name)\(recommended ? ", recommended" : "")")
                .accessibilityValue(on ? "selected" : "not selected")
                .accessibilityAddTraits(on ? .isSelected : [])
            VStack(alignment: .leading, spacing: 0) { content }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 8).fill(on ? T.pick : hover.on ? T.side : Color.clear))
        .overlay { if focused { RoundedRectangle(cornerRadius: 8).strokeBorder(T.accent, lineWidth: 2).allowsHitTesting(false) } }
        .animation(Motion.quick, value: on)
        .contentShape(Rectangle())
        .onHover { h in withAnimation(Motion.quick) { hover.on = h } }
        .pointer()
    }
}

struct OptionCard: View {
    @ObservedObject var call: CallModel
    let i: Int
    let oi: Int
    let compact: Bool
    let zoomed: Bool
    let maxPreview: CGFloat
    @StateObject private var hover: Flag
    @ObservedObject var labs = Labs.shared

    init(call: CallModel, i: Int, oi: Int, compact: Bool = false, zoomed: Bool = false, maxPreview: CGFloat = 280, hover: Flag = Flag()) {
        self.call = call; self.i = i; self.oi = oi; self.compact = compact; self.zoomed = zoomed; self.maxPreview = maxPreview
        _hover = StateObject(wrappedValue: hover)
    }

    var option: Option { call.shown(i).options[oi] }
    var on: Bool { call.q[i].picked.contains(oi) }
    var open: Bool { call.q[i].previewOpen == oi && option.preview != nil }
    var focused: Bool { call.kbFocus[i] == oi }

    var body: some View {
        let o = option
        let multi = call.request.questions[i].multiSelect ?? false
        let (label, recommended) = cleanLabel(o.label)
        OptionRow(n: oi + 1, on: on, multi: multi, focused: focused, name: label, recommended: recommended, pick: pick, hover: hover) {
            ViewThatFits(in: .horizontal) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 8) { nameLine(label, recommended); if !zoomed { Spacer(minLength: 4); tools(label) } }
                    details(o)
                }
                if compact {
                    VStack(alignment: .leading, spacing: 1) {
                        wrapped(label, recommended)
                        details(o)
                        if !zoomed { FlowRow(spacing: 12) { previewLink(label); Slot(.option(call, i, oi)); check }.padding(.top, 3) }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .top, spacing: 12) { wrapped(label, recommended).frame(maxWidth: .infinity, alignment: .leading); tools(label) }
                        details(o)
                    }
                }
            }
            if open, let p = o.preview { preview(p, label).padding(.leading, -11).padding(.top, 8).transition(.opacity) }
        }
        .onTapGesture {
            call.kbFocus[i] = nil
            if multi && o.preview != nil { animate { call.q[i].previewOpen = open ? nil : oi } } else { pick() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(label)\(o.description.map { ". " + $0 } ?? "")\(on ? ", selected" : "")")
        .accessibilityActions { if labs.enabled.contains(.checkClaim), call.live { Button("Fact-check") { call.verifyOption(i, oi) } } }
    }

    func name(_ label: String) -> Text { Text(label).font(TextKind.option.font).foregroundColor(T.ink) }

    @ViewBuilder func nameLine(_ label: String, _ recommended: Bool) -> some View {
        name(label).fixedSize().frame(height: 21)
        if recommended { tag }
    }

    func wrapped(_ label: String, _ recommended: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { nameLine(label, recommended) }
            VStack(alignment: .leading, spacing: 3) {
                name(label).lineSpacing(TextKind.option.leading).fixedSize(horizontal: false, vertical: true).padding(.vertical, 2)
                if recommended { tag }
            }
        }
    }

    var tag: some View { Tag(text: "Recommended", tint: .green).fixedSize() }

    /// Asks for no width of its own, so a long description never pushes the actions under the name.
    @ViewBuilder func details(_ o: Option) -> some View {
        if !zoomed, let d = o.description, !d.isEmpty {
            Text(d).type(.small).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 0, idealWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
    }

    func tools(_ label: String) -> some View {
        HStack(spacing: 12) { check; previewLink(label); Slot(.option(call, i, oi)) }.frame(height: 21).fixedSize()
    }

    /// Always takes its place, so the row keeps its size when the link appears.
    var check: some View { VerifyOptionButton(call: call, i: i, oi: oi).opacity(hover.on || focused || on ? 1 : 0) }

    @ViewBuilder func previewLink(_ label: String) -> some View {
        if option.preview != nil, !open {
            LinkButton(title: "Preview") { animate { call.q[i].previewOpen = oi } }.fixedSize()
                .help("Show preview (P)").accessibilityLabel("Show preview for \(label)")
        }
    }

    func preview(_ p: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Disclosure(title: "Preview", open: true) { animate { call.q[i].previewOpen = nil } }
                .help("Hide preview (P)").accessibilityLabel("Hide preview for \(label)")
            Group {
                if looksLikeCode(p) {
                    ScrollView([.horizontal, .vertical]) {
                        Text(p.trimmingCharacters(in: .newlines)).font(.system(size: 12, design: .monospaced)).lineSpacing(4).fixedSize().textSelection(.enabled)
                    }
                } else { ScrollView { MarkdownView(text: p) } }
            }
            .frame(maxHeight: max(120, maxPreview)).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 15).padding(.vertical, 2)
            .overlay(alignment: .leading) { Rectangle().fill(T.accent.opacity(0.4)).frame(width: 3) }
        }
    }

    func pick() { animate { call.select(i, oi) } }
}

/// A mockup, a diff, or lines that are mostly code without Markdown around them; its spacing matters.
func looksLikeCode(_ text: String) -> Bool {
    if MD.isMockup(text) { return true }
    let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    let markdown = text.contains("`") || text.contains("**") || text.contains("](") || lines.contains { l in
        ["#", "- ", "* ", "> ", "|"].contains { l.hasPrefix($0) } || l.first?.isNumber == true && l.contains(". ")
    }
    return !markdown && lines.filter { $0.contains { "=(){}<>;".contains($0) } }.count * 2 > lines.count
}

struct OtherCard: View {
    @ObservedObject var call: CallModel
    let i: Int
    @StateObject private var hover = Flag()
    var body: some View {
        let oi = call.otherIndex(i)
        let multi = call.request.questions[i].multiSelect ?? false
        let on = call.q[i].picked.contains(oi)
        OptionRow(n: oi + 1, on: on, multi: multi, focused: call.kbFocus[i] == oi, name: "Something else", recommended: false, pick: pick, hover: hover) {
            Text("Something else…").font(TextKind.option.font).foregroundColor(T.ink).frame(height: 21)
            if on {
                VStack(alignment: .leading, spacing: 6) {
                    AttachArea(call: call, key: "q\(i).other", text: $call.q[i].other, placeholder: "Your own answer", minHeight: 38, look: .ringed)
                    Text("Paste a picture with ⌘V").type(.meta).foregroundColor(T.muted)
                }.padding(.leading, -11).padding(.top, 7)
            }
        }
        .onTapGesture { pick() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Something else\(on ? ", selected" : "")")
    }

    func pick() {
        let oi = call.otherIndex(i), on = call.q[i].picked.contains(oi)
        call.kbFocus[i] = nil
        if !on || call.request.questions[i].multiSelect ?? false { animate { call.select(i, oi) } }
        if !on { focusField("q\(i).other") }
    }
}

struct NoteBox: View {
    @ObservedObject var call: CallModel
    @ObservedObject var labs = Labs.shared
    let i: Int
    /// Straight on the page, with the parent's own heading and How sure.
    var plain = false
    /// The height of the column around it; the note takes at most a part.
    var column: CGFloat = 760
    /// The button that moves on, which closes the row under the text.
    var next: NextButton? = nil
    @StateObject private var width = Length(0)
    @StateObject private var glow = Flag()

    var body: some View {
        let limit = max(95, min(column * 0.28, 200)), room = max(limit, column * 0.5), big = call.noteBig.contains(i)
        let full = width.value > 0 ? TextArea.height(of: call.q[i].note, width: width.value - (plain ? 20 : 4)) : 0
        VStack(alignment: .leading, spacing: 6) {
            DraftLine(call: call, i: i, linked: plain, draft: draft).disabled(!call.live)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    AttachArea(call: call, key: "q\(i).note", text: Binding(get: { call.q[i].note }, set: { call.q[i].note = $0; call.noteTyped(i) }),
                               placeholder: "Note for the agent", minHeight: 35, maxHeight: big ? room : limit, look: .bare)
                        .padding(.vertical, 1.5).padding(.leading, plain ? -10 : 2).padding(.trailing, plain ? 0 : 2)
                        .help("Anything the agent should know. Paste a picture with ⌘V.").disabled(!call.live)
                    if plain, full > limit { sizeButton(big).frame(height: 38) }
                }
                if !plain {
                    ViewThatFits(in: .horizontal) { tools(full > limit, big, short: false); tools(full > limit, big, short: true) }
                        .padding(.leading, 6).padding(.trailing, 8).padding(.bottom, 8)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width.value = $0 }
            .background(RoundedRectangle(cornerRadius: 8).fill(T.accent.opacity(glow.on ? 0.28 : 0)))
            .background(RoundedRectangle(cornerRadius: 8).fill(plain ? Color.clear : T.fill))
            .accessibilityElement(children: .contain)
        }
        .onChange(of: call.noteCue[i]) { _ in
            glow.on = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [glow] in withAnimation(.easeOut(duration: 1.6)) { glow.on = false } }
        }
    }

    func tools(_ overflows: Bool, _ big: Bool, short: Bool) -> some View {
        HStack(spacing: 2) {
            Group {
                Slot(.note(call, i))
                if canDraft {
                    if short { IconButton(icon: "sparkles", help: draftHelp) { draft() } }
                    else { ToolButton(title: "Draft from chat", icon: "sparkles") { draft() }.help(draftHelp) }
                }
            }.disabled(!call.live).environment(\.iconsOnly, short)
            Spacer(minLength: 4)
            if overflows { sizeButton(big) }
            next
        }.frame(minHeight: 32)
    }

    private var draftHelp: String { "Draft from chat: write the note from your chat about this question" }

    func sizeButton(_ big: Bool) -> some View {
        IconButton(icon: big ? "chevron.down" : "chevron.up", help: big ? "Smaller note" : "Bigger note") {
            if big { call.noteBig.remove(i) } else { call.noteBig.insert(i) }
        }
    }

    var canDraft: Bool {
        let st = call.q[i]
        return !st.drafted && !st.drafting && st.draftStatus == nil && !call.threads[i].isEmpty
            && !(st.note.isEmpty && labs.enabled.contains(.ghostNote) && call.ghostNote(i) != nil)
    }

    func draft() {
        if call.q[i].note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !call.q[i].noteEdited || confirmReplaceNote() {
            call.draftNote(i)
        }
    }
}

/// What the assistant did or can do about the note; nothing when there is nothing to say.
struct DraftLine: View {
    @ObservedObject var call: CallModel
    @ObservedObject var labs = Labs.shared
    let i: Int
    /// Offers the draft here, for a note without a row of its own under it.
    var linked = true
    let draft: () -> Void
    var body: some View {
        let st = call.q[i]
        if !call.live { EmptyView() }
        else if st.drafting {
            HStack(spacing: 6) { ProgressView().controlSize(.mini); words("Drafting…") }
        } else if let status = st.draftStatus {
            FlowRow(spacing: 10) {
                words(status, "exclamationmark.circle")
                LinkButton(title: "Draft anyway") { call.draftNote(i, firm: true) }
                LinkButton(title: "Dismiss") { call.q[i].draftStatus = nil }
            }
        } else if st.drafted {
            FlowRow(spacing: 10) {
                words("Drafted from your chat", "sparkle")
                if st.noteBackup != nil { LinkButton(title: "Undo") { call.undoDraft(i) } }
                LinkButton(title: "Draft again", action: draft)
            }
        } else if linked, st.note.isEmpty, !call.threads[i].isEmpty, !(labs.enabled.contains(.ghostNote) && call.ghostNote(i) != nil) {
            DraftLink(call: call, i: i, action: draft)
        }
    }

    func words(_ s: String, _ icon: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if let icon { Image(systemName: icon).font(.system(size: 11, weight: .medium)).foregroundColor(icon == "sparkle" ? T.ai : T.muted) }
            Text(s).type(.meta).foregroundColor(T.muted)
        }
    }
}

/// Greyed out until there is a chat about the question to draft from.
struct DraftLink: View {
    @ObservedObject var call: CallModel
    let i: Int
    let action: () -> Void
    var body: some View {
        let empty = call.threads[i].isEmpty
        LinkButton(title: "Draft from discussion", action: action)
            .disabled(empty || !call.live).opacity(empty ? 0.45 : 1)
            .help(empty ? "Ask about this question in the chat first, then draft the note from it" : "Write the note from your chat about this question")
    }
}

func inlineMarkdown(_ s: String) -> AttributedString {
    let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    return (try? AttributedString(markdown: s, options: opts)) ?? AttributedString(s)
}
