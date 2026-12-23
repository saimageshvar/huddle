import SwiftUI

struct DetailView: View {
    @Namespace private var tabNS
    @ObservedObject var store: Store
    @ObservedObject var call: CallModel
    @ObservedObject var layout = LayoutState.shared

    var inQuestion: Bool { call.tab < call.q.count }

    var body: some View {
        ZStack {
            if layout.zoomed && inQuestion { zoomBody } else { normalBody }
            if let big = call.bigImage, let img = NSImage(contentsOfFile: big) {
                ZStack {
                    Color.black.opacity(0.5).onTapGesture { call.bigImage = nil }
                    VStack(spacing: 10) {
                        Image(nsImage: img).resizable().scaledToFit().frame(maxWidth: 760, maxHeight: 520)
                        PrimaryButton(title: "Close") { call.bigImage = nil }
                    }.padding(20).background(RoundedRectangle(cornerRadius: 12).fill(T.page))
                }
            }
            if let f = call.flash {
                VStack { Spacer(); Text(f).padding(.horizontal, 14).padding(.vertical, 8)
                    .foregroundColor(T.inkText).background(RoundedRectangle(cornerRadius: 8).fill(T.ink)).padding(.bottom, 70) }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onAppear { NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: f]) }
            }
        }
        .animation(Motion.quick, value: call.flash)
    }

    var normalBody: some View {
        VStack(spacing: 0) {
            header
            Divider()
            tabs
            if !call.live { banner }
            content
            Divider()
            footer
        }
    }

    /// Mock 7: a narrow question column on the left, the chat taking the rest.
    var zoomBody: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack {
                    Text("Question \(call.tab + 1) of \(call.q.count)").foregroundColor(T.muted).lineLimit(1)
                    Spacer(minLength: 4)
                    if call.live {
                        OutlineButton(title: "Dismiss") { dismissQuestion() }.fixedSize()
                        OutlineButton(title: "Send back…") { openSendBack() }.fixedSize()
                    }
                }.padding(.horizontal, 16).padding(.vertical, 12)
                Divider()
                dots
                Divider()
                if !call.live { banner }
                QuestionView(call: call, i: call.tab, compact: true, caption: false).id(call.tab).disabled(!call.live).clipped()
                Divider()
                footer
            }.frame(width: 340)
            Divider()
            ChatPane(call: call, i: call.tab, zoomed: true).id(call.tab).frame(maxWidth: .infinity)
        }
    }

    var dots: some View {
        HStack(spacing: 8) {
            ForEach(0..<call.q.count, id: \.self) { i in
                Button { animate { call.tab = i } } label: {
                    Image(systemName: call.answered(i) ? "checkmark.circle.fill" : (call.tab == i ? "circle.inset.filled" : "circle"))
                        .foregroundColor(call.tab == i ? T.ink : T.muted)
                        .contentTransition(.symbolEffect(.replace))
                }.buttonStyle(.plain).pointer().help(call.header(i))
                .accessibilityLabel("Question \(i + 1), \(call.header(i)), \(call.answered(i) ? "answered" : "unanswered")")
                .accessibilityAddTraits(call.tab == i ? .isSelected : [])
            }
            if !call.single { Button { animate { call.tab = call.q.count } } label: { Text("Review").font(.callout) }.buttonStyle(.plain).pointer().foregroundColor(T.muted) }
            Spacer()
        }.padding(.horizontal, 16).padding(.vertical, 10)
    }

    var header: some View {
        HStack {
            Text(call.sessionName).font(.headline).lineLimit(1).help(call.sessionName)
            HStack(spacing: 4) {
                Text("·")
                if !call.request.branch.isEmpty { Image(systemName: "arrow.triangle.branch"); Text(call.request.branch).lineLimit(1).truncationMode(.middle).help(call.request.branch); Text("·") }
                Text(call.shortId).fixedSize()
            }.foregroundColor(T.muted)
            Spacer()
            Slot(.header(store, call))
            if call.live {
                OutlineButton(title: "Dismiss", icon: "xmark") { dismissQuestion() }.fixedSize().help("Drop the question so you can talk first (Esc twice)")
                OutlineButton(title: "Send back…", icon: "arrow.uturn.left") { openSendBack() }.fixedSize()
            }
        }.padding(.horizontal, 20).frame(height: LayoutState.barHeight)
    }

    func dismissQuestion() { store.respond(call, Response(kind: "dismiss", answers: nil, annotations: nil, reason: nil)) }

    func openSendBack() {
        if call.tab < call.q.count { call.q[call.tab].flagged = true }
        animate { call.sendBackOpen = true }
    }

    var tabs: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<call.q.count, id: \.self) { i in
                TabButton(ns: tabNS, selected: call.tab == i, label: call.header(i),
                          icon: call.answered(i) ? "checkmark.circle.fill" : "circle",
                          iconColor: call.answered(i) ? T.done : nil,
                          warn: call.visibleWarnings.contains { $0.w.q == i },
                          badge: !call.q[i].note.isEmpty) { animate { call.tab = i } }
                    .accessibilityLabel("\(call.header(i)), \(call.answered(i) ? "answered" : "unanswered")")
            }
            if !call.single { TabButton(ns: tabNS, selected: call.tab == call.q.count, label: "Review", icon: nil, badge: false) { animate { call.tab = call.q.count } } }
            Spacer()
        }
        .padding(.horizontal, 20).padding(.top, 8)
        .background(alignment: .bottom) { Rectangle().fill(T.border).frame(height: 1) }
    }

    var banner: some View {
        Text(call.state == .cancelled ? "The agent closed this question. Read-only; dismiss it from the inbox when you are done."
             : "This question is closed. Read-only; dismiss it from the inbox when you are done.")
            .font(.callout).foregroundColor(T.muted)
            .frame(maxWidth: .infinity, alignment: .leading).padding(12).background(T.faint)
    }

    @ViewBuilder var content: some View {
        if inQuestion {
            SplitPane(call: call, i: call.tab)
        } else {
            ReviewView(call: call).disabled(!call.live)
        }
    }

    var footer: some View {
        HStack {
            if call.tab == call.q.count && call.skippedCount > 0 {
                Label("\(call.skippedCount) question\(call.skippedCount == 1 ? "" : "s") skipped. You can still send.", systemImage: "exclamationmark.triangle")
                    .foregroundColor(T.muted)
            } else {
                Text("\(call.answeredCount) of \(call.q.count) answered").foregroundColor(T.muted)
            }
            Spacer()
            if call.single {
                PrimaryButton(title: call.answeredCount > 0 ? "Send answer →" : "Send without answering →", enabled: call.live) {
                    store.respond(call, call.answerResponse())
                }
                .help("Return, or ⌘↩ from anywhere")
            } else if call.tab < call.q.count {
                PrimaryButton(title: call.tab + 1 < call.q.count ? "Next →" : "Review →") { animate { call.tab += 1 } }
                    .help("Return")
            } else {
                OutlineButton(title: "Back", icon: "arrow.uturn.left") { animate { call.tab = call.q.count - 1 } }
                PrimaryButton(title: call.skippedCount > 0 ? "Send answers (\(call.skippedCount) skipped) →" : "Send answers →", enabled: call.live) {
                    store.respond(call, call.answerResponse())
                }
            }
        }.padding(.horizontal, 20).frame(height: LayoutState.barHeight)
    }
}

/// Question and chat side by side, with the draggable divider and the collapse strips (mock 8).
struct SplitPane: View {
    @ObservedObject var call: CallModel
    let i: Int
    @ObservedObject var layout = LayoutState.shared

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            HStack(spacing: 0) {
                if layout.questionCollapsed {
                    PaneStrip(icon: call.answered(i) ? "largecircle.fill.circle" : "circle", badge: call.answered(i) ? "◉ \(call.answeredCount)" : nil,
                              caption: "Q\(i + 1)", opens: 1) { animate { layout.questionCollapsed = false } }
                    Divider()
                    ChatPane(call: call, i: i, zoomed: false).id(i)
                } else if layout.chatCollapsed {
                    QuestionView(call: call, i: i, compact: false).id(i).disabled(!call.live)
                    Divider()
                    PaneStrip(icon: "bubble.left", badge: call.unread > 0 ? "\(call.unread) new" : nil, caption: nil, opens: -1) {
                        animate { layout.chatCollapsed = false }; call.unread = 0
                    }
                } else {
                    let q = min(max(w * CGFloat(layout.ratio), LayoutState.questionMin), w - LayoutState.chatMin)
                    QuestionView(call: call, i: i, compact: q < 420).id(i).disabled(!call.live).frame(width: q).clipped()
                        .opacity(layout.pendingCollapse == -1 ? 0.35 : 1)
                    SplitHandle(total: w)
                    ChatPane(call: call, i: i, zoomed: false).id(i)
                        .opacity(layout.pendingCollapse == 1 ? 0.35 : 1)
                }
            }.coordinateSpace(name: "split")
        }
    }
}

/// Folder tab (mocks 1, 2, 6): the selected one is outlined on three sides and covers the strip's bottom rule.
struct TabButton: View {
    let ns: Namespace.ID
    let selected: Bool
    let label: String
    let icon: String?
    var iconColor: Color? = nil
    var warn = false
    let badge: Bool
    let action: () -> Void
    @StateObject private var hover = Flag()
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icon = icon { Image(systemName: icon).font(.system(size: 13)).foregroundColor(iconColor ?? (selected ? T.ink : T.muted)).contentTransition(.symbolEffect(.replace)) }
                Text(label).fontWeight(selected ? .semibold : .regular).foregroundColor(selected ? T.ink : T.ink.opacity(0.8))
                if warn { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundColor(T.note).transition(.scale.combined(with: .opacity)) }
                if badge { Image(systemName: "bubble.left.fill").font(.system(size: 13)).foregroundColor(T.accent).help("Has a note") }
            }
            .padding(.horizontal, 16).padding(.vertical, 7)
            .background {
                if selected {
                    ZStack {
                        UnevenRoundedRectangle(topLeadingRadius: 8, topTrailingRadius: 8).fill(T.page)
                        OpenBottomTab(radius: 8).stroke(T.border, lineWidth: 1)
                    }.matchedGeometryEffect(id: "selectedTab", in: ns)
                }
            }
            .background { if !selected && hover.on { RoundedRectangle(cornerRadius: 8).fill(T.faint) } }
            .contentShape(Rectangle())
        }.buttonStyle(.plain).pointer()
        .onHover { h in withAnimation(Motion.quick) { hover.on = h } }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The tab outline without its bottom edge, so the selected tab opens into the pane below.
struct OpenBottomTab: Shape {
    let radius: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY + 1))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + radius))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX + radius, y: r.minY), radius: radius)
        p.addLine(to: CGPoint(x: r.maxX - radius, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY + radius), radius: radius)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY + 1))
        return p
    }
}

struct QuestionView: View {
    @ObservedObject var call: CallModel
    let i: Int
    var compact = false
    /// The zoom panel shows "Question n of m" in its own header.
    var caption = true

    var question: Question { call.request.questions[i] }
    var multi: Bool { question.multiSelect ?? false }

    var body: some View {
        GeometryReader { geo in
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if caption {
                        ViewThatFits(in: .horizontal) {
                            HStack { captionText; Spacer(); chips }
                            VStack(alignment: .leading, spacing: 6) { captionText; HStack { chips; Spacer() } }
                        }
                    } else {
                        HStack { Spacer(); chips }
                    }
                    let parts = call.shown(i).question.split(separator: "\n", maxSplits: 1).map(String.init)
                    Text(inlineMarkdown(parts.first ?? "")).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
                    if parts.count > 1 {
                        MarkdownView(text: parts[1].trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    Slot(.question(call, i))
                    ForEach(0..<question.options.count, id: \.self) { oi in
                        OptionCard(call: call, i: i, oi: oi, compact: compact, maxPreview: geo.size.height * 0.4)
                    }
                    OtherCard(call: call, i: i)
                    LabToolRow(call: call, i: i)
                    Slot(.answers(call, i))
                    WarningList(call: call, i: i)
                    GhostNoteView(call: call, i: i)
                    NoteBox(call: call, i: i).id("note")
                }.padding(20).frame(maxWidth: 720).frame(maxWidth: .infinity)
            }
            .onChange(of: call.noteJump[i]) { _ in
                // After the box has opened, so its full height is what comes into view.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { withAnimation(Motion.quick) { proxy.scrollTo("note", anchor: .bottom) } }
            }
            }
        }
        .onAppear { call.keyHandlers[i] = handleKey }
    }

    var captionText: some View { Text("Question \(i + 1) of \(call.q.count)").foregroundColor(T.muted).fixedSize() }

    var chips: some View {
        HStack(spacing: 10) {
            LinkButton(title: "Clear answer") { animate { call.clear(i) } }.fixedSize()
            HStack(spacing: 5) {
                Image(systemName: multi ? "checkmark.square" : "circle").font(.caption)
                Text(multi ? "Choose any · \(call.q[i].picked.count) selected" : "Choose one").font(.caption)
            }
            .fixedSize()
            .padding(.horizontal, 8).padding(.vertical, 3)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(T.border))
        }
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

func cleanLabel(_ s: String) -> (String, Bool) {
    for tag in [" (Recommended)", " (recommended)"] where s.hasSuffix(tag) {
        return (String(s.dropLast(tag.count)), true)
    }
    return (s, false)
}

struct FocusRing: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 13).stroke(T.ink.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [4, 3])).padding(-4)
    }
}

struct Marker: View {
    let on: Bool
    let multi: Bool
    var body: some View {
        Image(systemName: multi ? (on ? "checkmark.square.fill" : "square") : (on ? "largecircle.fill.circle" : "circle"))
            .foregroundColor(on ? T.accent : T.muted).font(.title3)
            .contentTransition(.symbolEffect(.replace))
    }
}

struct NumberBadge: View {
    let n: Int
    var body: some View {
        if n <= 9 {
            Text("\(n)").font(.caption.monospacedDigit()).foregroundColor(T.muted)
                .frame(width: 18, height: 18).overlay(RoundedRectangle(cornerRadius: 4).stroke(T.border))
                .accessibilityHidden(true)
        }
    }
}

struct OptionCard: View {
    @ObservedObject var call: CallModel
    let i: Int
    let oi: Int
    var compact = false
    var maxPreview: CGFloat = 280
    @StateObject private var hover = Flag()
    @StateObject private var overTools = Flag()
    @ObservedObject var labs = Labs.shared

    var body: some View {
        let o = call.shown(i).options[oi]
        let multi = call.request.questions[i].multiSelect ?? false
        let on = call.q[i].picked.contains(oi)
        let open = call.q[i].previewOpen == oi
        let (label, recommended) = cleanLabel(o.label)
        let focused = call.kbFocus[i] == oi
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 10) {
                NumberBadge(n: oi + 1)
                Button { pick() } label: { Marker(on: on, multi: multi) }.buttonStyle(.plain).pointer()
                    .accessibilityLabel("\(oi + 1). \(label)\(recommended ? ", recommended" : "")")
                    .accessibilityValue(on ? "selected" : "not selected")
                    .accessibilityAddTraits(on ? .isSelected : [])
                VStack(alignment: .leading, spacing: 3) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(label).fontWeight(.semibold).fixedSize()
                            if recommended { Chip(text: "Recommended").fixedSize() }
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text(label).fontWeight(.semibold).fixedSize(horizontal: false, vertical: true)
                            if recommended { Chip(text: "Recommended").fixedSize() }
                        }
                    }
                    if let d = o.description, !d.isEmpty { Text(d).font(.callout).foregroundColor(T.muted) }
                    Slot(.option(call, i, oi))
                }
                Spacer(minLength: 8)
                if o.preview != nil {
                    Button { animate { call.q[i].previewOpen = open ? nil : oi } } label: {
                        HStack(spacing: 4) { Image(systemName: "eye"); if !compact { Text("Preview") }; Image(systemName: open ? "chevron.up" : "chevron.down") }
                            .font(.callout).padding(.horizontal, 8).padding(.vertical, 4)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(T.border))
                            .hoverTint(6)
                    }.buttonStyle(.plain).pointer()
                    .accessibilityLabel("\(open ? "Hide" : "Show") preview for \(label)")
                    .help(open ? "Hide preview" : "Show preview")
                    .fixedSize()
                    .onHover { h in withAnimation(Motion.quick) { overTools.on = h } }
                }
            }.padding(12)
            let tools = call.live && labs.enabled.contains(.checkClaim)
            if tools || (on && call.live) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { optionTools; Spacer(minLength: 8); if on { answerButtons } }.padding(.leading, 56)
                    VStack(alignment: .leading, spacing: 8) {
                        if tools { HStack(spacing: 6) { optionTools }.padding(.leading, 56) }
                        if on { HStack(spacing: 6) { Spacer(minLength: 0); answerButtons } }
                    }
                }
                .onHover { h in withAnimation(Motion.quick) { overTools.on = h } }
                .padding(.horizontal, 12).padding(.bottom, 10).padding(.top, -4)
            }
            if open, let p = o.preview {
                Rectangle().fill(T.border).frame(height: 1).mask(DashedRule())
                Group {
                    if MD.isMockup(p) { VerbatimBlock(text: p).padding(12) }
                    else { ScrollView { MarkdownView(text: p).padding(12) } }
                }.frame(maxHeight: max(120, maxPreview))
                .transition(.opacity)
            }
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(on ? T.accent.opacity(0.08) : hover.on && !overTools.on ? T.ink.opacity(0.03) : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? T.accent : hover.on && !overTools.on ? T.ink.opacity(0.35) : T.border, lineWidth: on ? 2 : 1))
        .animation(Motion.quick, value: on)
        .overlay { if focused { FocusRing() } }
        .contentShape(Rectangle())
        .onHover { h in withAnimation(Motion.quick) { hover.on = h } }
        .pointer()
        .onTapGesture {
            call.kbFocus[i] = nil
            if multi && o.preview != nil { animate { call.q[i].previewOpen = open ? nil : oi } } else { pick() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(label)\(o.description.map { ". " + $0 } ?? "")\(on ? ", selected" : "")")
    }

    @ViewBuilder var optionTools: some View {
        VerifyOptionButton(call: call, i: i, oi: oi)
    }

    @ViewBuilder var answerButtons: some View {
        Button { call.openNote(i) } label: {
            HStack(spacing: 4) { Image(systemName: "square.and.pencil"); Text(call.q[i].note.isEmpty ? "Add note" : "Edit note") }
                .font(.callout).padding(.horizontal, 10).padding(.vertical, 4)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(T.border)).hoverTint(6)
        }.buttonStyle(.plain).pointer().fixedSize().help("Write a note for the agent with this answer")
        Button { call.advance() } label: {
            HStack(spacing: 4) { Text(call.advanceTitle); Image(systemName: "arrow.right") }
                .font(.callout.weight(.semibold)).foregroundColor(.white)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(T.accent))
        }.buttonStyle(.plain).pointer().fixedSize().help("Return").transition(.opacity)
    }

    func pick() { animate { call.select(i, oi) } }
}

/// A 1 pt dashed line: the rule between an option's header and its open preview (mock 3).
struct DashedRule: View {
    var body: some View {
        GeometryReader { g in
            Path { p in p.move(to: .zero); p.addLine(to: CGPoint(x: g.size.width, y: 0)) }
                .stroke(style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
        }
    }
}

struct OtherCard: View {
    @ObservedObject var call: CallModel
    let i: Int
    var body: some View {
        let oi = call.otherIndex(i)
        let multi = call.request.questions[i].multiSelect ?? false
        let on = call.q[i].picked.contains(oi)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                NumberBadge(n: oi + 1)
                Marker(on: on, multi: multi)
                Text("Something else…").fontWeight(.semibold)
                Spacer()
            }
            if on {
                AttachArea(call: call, key: "q\(i).other", text: $call.q[i].other, placeholder: "Your own answer", minHeight: 70)
                Text("Paste an image with ⌘V. Click a thumbnail to enlarge.").font(.caption).foregroundColor(T.muted)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(on ? T.accent.opacity(0.08) : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(on ? T.accent : T.border, lineWidth: on ? 2 : 1))
        .animation(Motion.quick, value: on)
        .overlay { if call.kbFocus[i] == oi { FocusRing() } }
        .contentShape(Rectangle())
        .pointer()
        .onTapGesture {
            call.kbFocus[i] = nil
            if !on || multi { animate { call.select(i, oi) } }
            if !on { focusField("q\(i).other") }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Something else\(on ? ", selected" : "")")
    }
}

struct NoteBox: View {
    @ObservedObject var call: CallModel
    let i: Int
    @StateObject private var glowFlag = Flag()
    private var glow: Bool { glowFlag.on }
    var body: some View {
        box
            .animation(Motion.quick, value: call.q[i].note.isEmpty)
            .animation(Motion.quick, value: call.noteOpen.contains(i))
            .onChange(of: call.noteCue[i]) { _ in
                glowFlag.on = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [glowFlag] in withAnimation(.easeOut(duration: 1.6)) { glowFlag.on = false } }
            }
    }

    @ViewBuilder var box: some View {
        let st = call.q[i]
        if st.note.isEmpty && !st.drafting && st.draftStatus == nil && !call.noteOpen.contains(i) {
            HStack(spacing: 10) {
                Button { call.openNote(i) } label: {
                    HStack(spacing: 6) { Image(systemName: "plus"); Text("Note for the agent") }
                }.buttonStyle(.plain).pointer().foregroundColor(T.muted).disabled(!call.live)
                Text("·").foregroundColor(T.muted)
                DraftLink(call: call, i: i) { draft() }
                Spacer()
            }.padding(.vertical, 4).transition(.opacity)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.pencil")
                    Text("Note for the agent").fontWeight(.semibold)
                    Text("optional").foregroundColor(T.muted)
                }
                AttachArea(call: call, key: "q\(i).note", text: Binding(get: { call.q[i].note }, set: { call.q[i].note = $0; call.noteTyped(i) }),
                           placeholder: "Anything the agent should know. Paste an image with ⌘V.", minHeight: 44)
                if let status = st.draftStatus {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.circle").foregroundColor(T.muted)
                        Text(status).foregroundColor(T.muted)
                        Spacer()
                        LinkButton(title: "✦ Draft anyway") { call.draftNote(i, firm: true) }
                        LinkButton(title: "Dismiss") { call.q[i].draftStatus = nil }
                    }
                }
                HStack(spacing: 10) {
                    if st.drafted { Chip(text: "✦ Drafted from your chat") }
                    Spacer()
                    if st.drafting {
                        ProgressView().controlSize(.small)
                        Text("drafting…").foregroundColor(T.muted)
                    } else if st.drafted {
                        if st.noteBackup != nil { LinkButton(title: "↩ Undo") { call.undoDraft(i) } }
                        LinkButton(title: "✦ Draft again") { draft() }
                    } else {
                        DraftLink(call: call, i: i) { draft() }
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10).fill(T.accent.opacity(glow ? 0.16 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(T.accent.opacity(glow ? 0.8 : 0), lineWidth: 1.5))
            .padding(.horizontal, -10)
            .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
        }
    }

    func draft() {
        if call.q[i].note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !call.q[i].noteEdited || confirmReplaceNote() {
            call.draftNote(i)
        }
    }
}

/// Always shown (mocks 1, 5, 7); greyed out until there is a chat about the question to draft from.
struct DraftLink: View {
    @ObservedObject var call: CallModel
    let i: Int
    let action: () -> Void
    var body: some View {
        let empty = call.threads[i].isEmpty
        LinkButton(title: "✦ Draft from discussion", action: action)
            .disabled(empty || !call.live).opacity(empty ? 0.45 : 1)
            .help(empty ? "Ask about this question in the chat first, then draft the note from it" : "Write the note from your chat about this question")
    }
}

func inlineMarkdown(_ s: String) -> AttributedString {
    let opts = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    return (try? AttributedString(markdown: s, options: opts)) ?? AttributedString(s)
}
