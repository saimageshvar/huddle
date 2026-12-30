import SwiftUI

final class PrefsObject: ObservableObject {
    static let shared = PrefsObject()
    @Published var model = Prefs.model { didSet { Prefs.model = model } }
    @Published var effort = Prefs.effort { didSet { Prefs.effort = effort } }
}

struct ChatPane: View {
    @ObservedObject var call: CallModel
    let i: Int
    var zoomed = false
    @ObservedObject var prefs = PrefsObject.shared
    @ObservedObject var layout = LayoutState.shared
    @ObservedObject var labs = Labs.shared

    @StateObject private var follow = FollowState()

    var thread: [ChatMsg] { call.threads[i] }
    var busy: Bool { thread.contains { $0.live } }
    var slashOpen: Bool { labs.enabled.contains(.slashPalette) && !call.slashMatches(i, call.q[i].input).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            header
            column(StoryHeader(call: call))
            VStack(spacing: 0) {
                messages
                if !busy && call.live {
                    // The menu floats over this row; hiding it keeps its words out from under the menu's corner.
                    column(asks).opacity(slashOpen ? 0 : 1)
                }
            }
            .overlay(alignment: .bottomLeading) {
                column(SlashPalette(call: call, i: i).padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12).frame(maxWidth: .infinity, alignment: .leading))
            }
            column(composer)
        }.background(T.side)
    }

    /// The bigger chat keeps to a centred column: 620 wide inside its 16 of padding.
    func column<V: View>(_ v: V) -> some View {
        v.frame(maxWidth: zoomed ? 652 : .infinity).frame(maxWidth: .infinity)
    }

    var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles").font(.system(size: 14, weight: .semibold)).foregroundColor(T.ai).accessibilityHidden(true)
            Text("Assistant").font(.system(size: 13, weight: .semibold)).foregroundColor(T.ink).lineLimit(1).fixedSize()
            Spacer(minLength: 8)
            tools
        }.padding(.leading, 16).padding(.trailing, 10).frame(height: LayoutState.barHeight)
    }

    var tools: some View {
        HStack(spacing: 2) {
            if labs.enabled.contains(.compare) && call.live && call.request.questions[i].options.count > 1 {
                TextButton(title: "Compare") { call.compareOptions(i) }.disabled(busy).help("Ask for a side-by-side table of the options")
            }
            IconButton(icon: zoomed ? "arrow.up.right.and.arrow.down.left" : "arrow.down.left.and.arrow.up.right",
                       help: zoomed ? "Exit zoom" : "Zoom the chat") { layout.zoomed.toggle() }
        }.fixedSize()
    }

    var messages: some View {
        _ = ScrollIntent.shared
        return ScrollViewReader { proxy in
            ScrollView {
                column(LazyVStack(alignment: .leading, spacing: 12) {
                    if thread.isEmpty {
                        Text("Ask the assistant about this question. It has read the conversation.").type(.small).foregroundColor(T.muted)
                    }
                    ForEach(thread) { m in MsgView(call: call, i: i, msg: m).modifier(Arrive(born: m.time)) }
                    if let who = call.waitingOn[i], !busy {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Waiting for \(who) to report back…").type(.small).foregroundColor(T.muted)
                        }.padding(.leading, 32)
                    }
                    Color.clear.frame(height: 1).id("end")
                }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 11))
            }
            .onScrollGeometryChange(for: CGFloat.self) { g in g.contentSize.height - g.contentOffset.y - g.containerSize.height } action: { _, away in
                if ScrollIntent.shared.userIsScrolling { follow.on = away < 40 }
            }
            .onChange(of: thread.last?.text) { _, _ in if follow.on { proxy.scrollTo("end") } }
            .onChange(of: thread.last?.steps.count) { _, _ in if follow.on { proxy.scrollTo("end") } }
            .onChange(of: thread.count) { _, _ in
                if thread.last?.mine == true { follow.on = true }
                if follow.on { proxy.scrollTo("end") }
            }
            // A finished reply grows its tools and the links below take room, so the end moves once more.
            .onChange(of: busy) { _, _ in if follow.on { DispatchQueue.main.async { proxy.scrollTo("end") } } }
            .overlay(alignment: .bottom) {
                if !follow.on && (busy || call.waitingOn[i] != nil) {
                    Button { follow.on = true; withAnimation(Motion.quick) { proxy.scrollTo("end") } } label: {
                        HStack(spacing: 4) { Image(systemName: "arrow.down"); Text("Latest") }
                            .font(.system(size: 12, weight: .medium)).padding(.horizontal, 10).padding(.vertical, 5)
                            .foregroundColor(T.ink).background(Capsule().fill(T.pop).floating())
                    }.buttonStyle(.plain).pointer().padding(.bottom, 8).transition(.opacity)
                }
            }
        }
    }

    var asks: some View {
        FlowRow(spacing: 14, lineSpacing: 4) {
            LinkButton(title: "Ask the advisor") { call.askAdvisor(i) }
                .help("A second, independent agent reviews this question and its choices and gives an opinion")
            let ask = "What would you pick, and why?"
            LinkButton(title: "What would you pick?") { call.sendChat(i, ask) }.help("Asks: \(ask)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.bottom, 12)
    }

    var composer: some View {
        VStack(alignment: .leading, spacing: 0) {
            AttachArea(call: call, key: "q\(i).chat", text: $call.q[i].input,
                       placeholder: labs.enabled.contains(.slashPalette) ? "Ask about this question, or type /" : "Ask about this question",
                       minHeight: 35, maxHeight: 240, submitOnEnter: true, onSubmit: send, look: .bare)
                .foregroundColor(T.ink)
                .help("Enter sends, Shift-Enter adds a line. /note and some words drafts a note.")
                .padding(.horizontal, 2).padding(.top, 3)
                .disabled(!call.live)
            HStack(spacing: 5) {
                ModelPicker(call: call)
                CostMeter(call: call)
                Spacer(minLength: 3)
                sendButton
            }.padding(.leading, 6).padding(.trailing, 12).padding(.top, 2).padding(.bottom, 10)
        }
        .background(RoundedRectangle(cornerRadius: 10).fill(T.pop).shadow(color: T.dim.opacity(0.25), radius: 6, y: 2))
        .padding(.horizontal, 16).padding(.bottom, 14)
    }
}

extension ChatPane {
    var canSend: Bool {
        let key = "q\(i).chat"
        return !call.q[i].input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !(call.attachments[key] ?? []).isEmpty || !(call.pastes[key] ?? []).isEmpty
    }

    func send() { if !call.runSlash(i, call.q[i].input) { call.sendChat(i, call.q[i].input) } }

    var sendButton: some View {
        Button(action: send) {
            Image(systemName: "arrow.up").font(.system(size: 12, weight: .bold)).frame(width: 24, height: 24)
                .foregroundColor(T.onAccent).background(Circle().fill(T.accent)).contentShape(Circle())
        }
        .buttonStyle(Unfaded()).pointer(active: canSend).opacity(call.live ? 1 : 0.4)
        .disabled(!canSend || !call.live).help("Send (Enter)").accessibilityLabel("Send (Enter)")
    }
}

struct Unfaded: ButtonStyle {
    func makeBody(configuration c: Configuration) -> some View { c.label.opacity(c.isPressed ? 0.7 : 1) }
}

/// At most 80% of the pane, which is the offered width plus its 16 of padding on each side.
struct TrailingBubble: Layout {
    private func fit(_ s: LayoutSubview, _ width: CGFloat?) -> CGSize {
        s.sizeThatFits(ProposedViewSize(width: width.map { min($0, ($0 + 32) * 0.8) }, height: nil))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let own = fit(subviews[0], proposal.width)
        return CGSize(width: proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? own.width, height: own.height)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: CGPoint(x: b.maxX, y: b.minY), anchor: .topTrailing, proposal: ProposedViewSize(fit(subviews[0], b.width)))
    }
}

/// Whether the chat should keep following new text: it stops once the reader scrolls up and resumes at the bottom.
final class FollowState: ObservableObject { @Published var on = true }

/// Tells a scroll the reader made from one the view made itself, by watching wheel and trackpad events.
final class ScrollIntent {
    static let shared = ScrollIntent()
    private var last = Date.distantPast
    var userIsScrolling: Bool { Date().timeIntervalSince(last) < 0.6 }
    private init() {
        NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [self] e in last = Date(); return e }
    }
}

func hhmm(_ d: Date) -> String {
    let f = DateFormatter()
    f.dateFormat = "HH:mm"
    return f.string(from: d)
}

struct PasteChip: View {
    let paste: PastedText
    var onRemove: (() -> Void)? = nil
    @StateObject private var open = Flag()
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "paperclip")
                Button { open.on.toggle() } label: {
                    HStack(spacing: 4) { Text(paste.label).lineLimit(1); Image(systemName: open.on ? "chevron.up" : "chevron.down") }.contentShape(Rectangle())
                }.buttonStyle(.plain).pointer()
                if let r = onRemove {
                    Button(action: r) { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).pointer().help("Remove pasted text").accessibilityLabel("Remove pasted text")
                }
            }
            .font(.system(size: 12, weight: .medium))
            if open.on {
                ScrollView { Text(paste.text).font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(maxHeight: 200)
            }
        }
    }
}

/// The text after a `Note:` line in a reply, when there is one.
func noteSection(_ text: String) -> String? {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    guard let k = lines.lastIndex(where: { $0.trimmingCharacters(in: CharacterSet(charactersIn: "*#_ ")).lowercased().hasPrefix("note:") }) else { return nil }
    let head = lines[k].trimmingCharacters(in: CharacterSet(charactersIn: "*#_ ")).dropFirst(5)
    let out = ([String(head)] + lines[(k + 1)...]).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    return out.isEmpty ? nil : out
}

struct ChatPick { let q: Int; let options: [Int] }

/// Splits a trailing `PICK: Qn 1,2` line off an assistant reply; the line is also hidden while it is still streaming in.
func splitPick(_ raw: String, call: CallModel) -> (String, ChatPick?) {
    let text = splitReply(raw).body
    var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
    guard let last = lines.last, last.uppercased().hasPrefix("PICK:") else { return (text, nil) }
    let body = lines.dropLast().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    let parts = last.dropFirst(5).split(separator: " ", omittingEmptySubsequences: true)
    guard parts.count == 2, parts[0].uppercased().hasPrefix("Q"), let n = Int(parts[0].dropFirst()), (1...call.q.count).contains(n) else { return (body, nil) }
    let count = call.request.questions[n - 1].options.count
    let idx = parts[1].split(separator: ",").compactMap { p in Int(p).map { $0 - 1 } ?? p.lowercased().unicodeScalars.first.map { Int($0.value) - 97 } }.filter { (0..<count).contains($0) }
    return (body, idx.isEmpty ? nil : ChatPick(q: n - 1, options: idx))
}

struct MsgView: View {
    @ObservedObject var call: CallModel
    let i: Int
    let msg: ChatMsg
    @ObservedObject var labs = Labs.shared
    @StateObject private var addedFlag = Flag()
    private var added: Bool { addedFlag.on }

    var body: some View {
        if msg.action != nil { ActionRow(call: call, i: i, msg: msg) } else if msg.mine { mine } else { theirs }
    }

    var mine: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 12, bottomTrailingRadius: 3, topTrailingRadius: 12)
        return TrailingBubble {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(msg.images, id: \.self) { p in
                    if let img = NSImage(contentsOfFile: p) {
                        Image(nsImage: img).resizable().scaledToFit().frame(maxWidth: 220, maxHeight: 140)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .onTapGesture { call.bigImage = p }.pointer()
                    }
                }
                if !msg.text.isEmpty { Text(msg.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                ForEach(msg.pasted) { p in PasteChip(paste: p) }
            }
            .font(.system(size: 14, weight: .medium)).lineSpacing(TextKind.body.leading)
            .padding(.horizontal, 13).padding(.vertical, 10)
            .foregroundColor(T.onAccent)
            .background(shape.fill(T.accent))
            .help(hhmm(msg.time))
            .accessibilityElement(children: .contain).accessibilityLabel("Your message")
        }
    }

    var theirs: some View {
        let (shown, pick) = splitPick(msg.text, call: call)
        let finished = !msg.live && !msg.failed && !msg.text.isEmpty
        let chips = call.live && labs.enabled.contains(.chips) && call.threads[i].last(where: { !$0.mine && $0.action == nil })?.id == msg.id
            ? replyChips(splitReply(msg.text).block) : []
        let offered = finished && call.live ? pick : nil
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: "sparkles").font(.system(size: 11, weight: .semibold)).foregroundColor(Tint.purple.fg)
                .frame(width: 24, height: 24).background(Circle().fill(Tint.purple.bg)).padding(.top, 6)
                .accessibilityLabel("Assistant")
            VStack(alignment: .leading, spacing: 4) {
                bubble(shown).help(hhmm(msg.time))
                if msg.live { writing } else if finished { replyTools(shown) }
                if labs.enabled.contains(.confidence), let b = splitReply(msg.text).block { ConfidenceView(call: call, i: i, block: b).padding(.top, 4) }
                if offered != nil || !chips.isEmpty {
                    FlowRow(spacing: 14, lineSpacing: 6) {
                        if let p = offered { pickButton(p) }
                        ReplyChipsView(call: call, i: i, chips: chips)
                    }.padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    var writing: some View {
        HStack(spacing: 8) {
            TimelineView(.periodic(from: msg.time, by: 1)) { t in
                Text("\(msg.text.isEmpty || !msg.steps.isEmpty ? "Working" : "Writing")… \(elapsed(t.date))")
                    .font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundColor(T.muted).lineLimit(1)
            }
            Spacer(minLength: 8)
            ToolButton(title: "Stop", icon: "square") { call.stopChat() }.help("Stop the answer")
        }.padding(.trailing, -8).frame(height: 26)
    }

    private func elapsed(_ now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(msg.time)))
        return s < 60 ? "\(s)s" : "\(s / 60)m \(s % 60)s"
    }

    func replyTools(_ shown: String) -> some View {
        FlowRow(spacing: 0) {
            if call.live {
                ToolButton(title: added ? "Added to note" : "Add to note", icon: added ? "checkmark" : "square.and.pencil", active: added) {
                    let n = call.q[i].note
                    let add = noteSection(shown) ?? shown
                    call.q[i].note = n.isEmpty ? add : n + "\n" + add
                    call.noteTyped(i)
                    call.cueNote(i, "Added to the note for Q\(i + 1)")
                    withAnimation(Motion.quick) { addedFlag.on = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [addedFlag] in withAnimation(Motion.quick) { addedFlag.on = false } }
                }
            }
            if call.live, labs.enabled.contains(.checkClaim), !call.chatBusy {
                ToolButton(title: "Verify", icon: "checkmark.seal") { call.verifyReply(i, shown) }
            }
            ToolButton(title: "Copy", icon: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(shown, forType: .string)
            }
        }.padding(.horizontal, -8)
    }

    @ViewBuilder func pickButton(_ p: ChatPick) -> some View {
        let qs = call.request.questions[p.q]
        let names = p.options.map { cleanLabel(qs.options[$0].label).0 }.joined(separator: ", ")
        let done = Set(p.options).isSubset(of: call.q[p.q].picked)
        Button {
            call.kbFocus[p.q] = nil
            animate {
                for o in p.options where !call.q[p.q].picked.contains(o) { call.select(p.q, o) }
                if p.q != call.tab { call.tab = p.q }
            }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if done { Image(systemName: "checkmark") }
                Text(done ? "Selected: \(names)" : "Select \(names)").multilineTextAlignment(.leading)
            }
            .font(.system(size: 12, weight: .medium)).foregroundColor(done ? T.muted : T.link).contentShape(Rectangle())
        }.buttonStyle(Unfaded()).disabled(done).pointer(active: !done)
    }

    func bubble(_ shown: String) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: 3, bottomTrailingRadius: 12, topTrailingRadius: 12)
        return Group {
            if shown.isEmpty {
                StepList(steps: msg.steps)
            } else if msg.failed {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").accessibilityLabel("Failed")
                    Text(msg.text).textSelection(.enabled)
                }.foregroundColor(Tint.red.fg)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    MarkdownView(text: shown)
                    if msg.live, !msg.steps.isEmpty { StepList(steps: msg.steps) }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .type(.body).foregroundColor(T.ink)
        .padding(.horizontal, 13).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(msg.failed ? Tint.red.bg : T.bubble))
    }
}

/// The newest steps of a reply being worked on: a tick for what is finished, and what is happening now.
struct StepList: View {
    let steps: [ChatStep]
    static let most = 5
    var body: some View {
        let hidden = max(0, steps.count - StepList.most)
        VStack(alignment: .leading, spacing: 5) {
            if hidden > 0 { Text("\(hidden) earlier step\(hidden == 1 ? "" : "s")").foregroundColor(T.muted) }
            ForEach(Array(steps.enumerated()).suffix(StepList.most), id: \.offset) { _, s in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Image(systemName: s.done ? "checkmark" : "arrow.right").font(.system(size: 10, weight: .semibold)).frame(width: 12)
                        .accessibilityLabel(s.done ? "Done" : "Now")
                    Text(s.label).lineLimit(2)
                }.foregroundColor(s.done ? T.muted : T.ink)
            }
            if steps.allSatisfy(\.done) { Text("Thinking…").italic().foregroundColor(T.muted) }
        }.type(.small)
    }
}

func confirmReplaceNote() -> Bool {
    let a = NSAlert()
    a.messageText = "Replace your note?"
    a.informativeText = "The draft replaces what is in the note now. You can undo it."
    a.addButton(withTitle: "Replace")
    a.addButton(withTitle: "Cancel")
    return a.runModal() == .alertFirstButtonReturn
}

final class PickerState: ObservableObject {
    @Published var open = false
    @Published var hot = Prefs.model
}

/// One pill for model and effort. Its popover lists model names; the one under the pointer shows its efforts beside it.
struct ModelPicker: View {
    var call: CallModel? = nil
    @ObservedObject var labs = Labs.shared
    @ObservedObject var prefs = PrefsObject.shared
    @StateObject private var st = PickerState()

    var body: some View {
        Button { st.hot = prefs.model; st.open.toggle() } label: {
            HStack(spacing: 5) {
                Text("\(shownModel) · \(prefs.effort.capitalized)").lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .font(.system(size: 12)).foregroundColor(T.muted)
            .padding(.horizontal, 6).frame(height: 24)
            .contentShape(Rectangle()).hoverTint(6)
        }
        .buttonStyle(.plain).pointer().fixedSize()
        .accessibilityLabel("Model and effort: \(Prefs.modelName(prefs.model)), \(prefs.effort) effort")
        .help("Model and effort for the assistant")
        .popover(isPresented: Binding(get: { st.open }, set: { st.open = $0 }), arrowEdge: .bottom) { panel }
    }

    var auto: Bool { labs.enabled.contains(.autoModel) && call != nil }
    var current: String { auto ? call!.effectiveModel : prefs.model }
    var shownModel: String {
        guard auto, let c = call else { return Prefs.modelName(prefs.model) }
        return c.modelOverride == nil ? "Auto: " + Prefs.modelName(c.autoModel) : Prefs.modelName(c.effectiveModel)
    }

    var panel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 2) {
                    ForEach(Prefs.models, id: \.id) { m in
                        PickerRow(title: m.name, checked: current == m.id, lit: st.hot == m.id, chevron: true) {
                            if auto, let c = call { c.modelOverride = m.id } else { prefs.model = m.id }
                            st.open = false
                        } hover: { if $0 { st.hot = m.id } }
                    }
                }.frame(width: 150)
                VStack(spacing: 2) {
                    ForEach(Prefs.efforts, id: \.self) { e in
                        PickerRow(title: e.capitalized, checked: current == st.hot && prefs.effort == e, lit: false, chevron: false) {
                            if auto, let c = call { c.modelOverride = st.hot } else { prefs.model = st.hot }
                            prefs.effort = e; st.open = false
                        } hover: { _ in }
                    }
                }.frame(width: 118)
            }
            Text("Applies from your next message").type(.tiny).foregroundColor(T.muted).padding(.horizontal, 8)
        }.padding(8).fixedSize().background(T.pop)
    }
}

struct PickerRow: View {
    let title: String
    let checked: Bool
    let lit: Bool
    let chevron: Bool
    let action: () -> Void
    let hover: (Bool) -> Void
    @StateObject private var over = Flag()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).opacity(checked ? 1 : 0).frame(width: 12)
                Text(title).lineLimit(1).fixedSize()
                Spacer(minLength: 8)
                if chevron { Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundColor(T.muted) }
            }
            .font(.system(size: 13)).foregroundColor(T.ink)
            .padding(.horizontal, 8).frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 6).fill(over.on || lit ? T.fill : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).pointer().accessibilityAddTraits(checked ? .isSelected : [])
        .onHover { over.on = $0; hover($0) }
    }
}
