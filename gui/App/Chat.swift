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

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            StoryHeader(call: call)
            messages
            Divider()
            SlashPalette(call: call, i: i)
            composer
        }.background(T.faint.opacity(0.5))
    }

    var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { title; if !zoomed { pickers }; Spacer(minLength: 8); tools() }
            twoRows(short: false)
            twoRows(short: true)
        }.padding(.horizontal, 16).padding(.vertical, 8)
    }

    func twoRows(short: Bool) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) { title; Spacer(minLength: 0); tools(short: short) }
            if !zoomed { HStack(spacing: 8) { pickers; Spacer(minLength: 0) } }
        }
    }

    var title: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkle")
            Text("Ask about it").fontWeight(.semibold).lineLimit(1).fixedSize()
        }
    }

    func tools(short: Bool = false) -> some View {
        HStack(spacing: 8) {
            if labs.enabled.contains(.compare) && call.live && call.request.questions[i].options.count > 1 {
                Button { call.compareOptions(i) } label: {
                    HStack(spacing: 5) { Image(systemName: "tablecells"); if !short { Text("Compare") } }
                        .padding(.horizontal, 9).padding(.vertical, 6).overlay(RoundedRectangle(cornerRadius: 8).stroke(T.border)).hoverTint()
                }.buttonStyle(.plain).pointer().disabled(busy).accessibilityLabel("Compare").help("Ask for a side-by-side table of the options")
            }
            if zoomed { pickers }
            Button { layout.zoomed.toggle() } label: {
                HStack(spacing: 5) {
                    Image(systemName: zoomed ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                    if zoomed { Text("Exit zoom") }
                }.padding(.horizontal, 9).padding(.vertical, 6).overlay(RoundedRectangle(cornerRadius: 8).stroke(T.border)).hoverTint()
            }.buttonStyle(.plain).pointer().help(zoomed ? "Exit zoom" : "Zoom the chat")
        }.fixedSize()
    }

    var pickers: some View { HStack(spacing: 8) { ModelPicker(call: call); CostMeter(call: call) } }

    var messages: some View {
        _ = ScrollIntent.shared
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    BriefCard(call: call, i: i)
                    if thread.isEmpty {
                        Text("Ask the assistant about this question. It has read the conversation.").foregroundColor(T.muted)
                    }
                    ForEach(thread) { m in MsgView(call: call, i: i, msg: m).modifier(Arrive(born: m.time)) }
                    if let who = call.waitingOn[i], !busy {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Waiting for \(who) to report back…").foregroundColor(T.muted)
                        }.padding(.leading, 36)
                    }
                    if !busy && call.live { chips }
                    Color.clear.frame(height: 1).id("end")
                }.padding(16)
            }
            .onScrollGeometryChange(for: CGFloat.self) { g in g.contentSize.height - g.contentOffset.y - g.containerSize.height } action: { _, away in
                if ScrollIntent.shared.userIsScrolling { follow.on = away < 40 }
            }
            .onChange(of: thread.last?.text) { _, _ in if follow.on { proxy.scrollTo("end") } }
            .onChange(of: thread.count) { _, _ in
                if thread.last?.mine == true { follow.on = true }
                if follow.on { proxy.scrollTo("end") }
            }
            .overlay(alignment: .bottom) {
                if !follow.on && (busy || call.waitingOn[i] != nil) {
                    Button { follow.on = true; withAnimation(Motion.quick) { proxy.scrollTo("end") } } label: {
                        HStack(spacing: 4) { Image(systemName: "arrow.down"); Text("Latest") }
                            .font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 5)
                            .foregroundColor(T.inkText).background(Capsule().fill(T.ink))
                    }.buttonStyle(.plain).pointer().padding(.bottom, 10).transition(.opacity)
                }
            }
        }
    }

    var advisorCard: some View {
        Button { call.askAdvisor(i) } label: {
            HStack(spacing: 6) {
                Image(systemName: "person.2.wave.2").foregroundColor(T.accent)
                Text("Ask the advisor").fontWeight(.semibold)
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .overlay(Capsule().stroke(T.accent.opacity(0.6)))
            .contentShape(Capsule()).hoverTint(14)
        }.buttonStyle(.plain).pointer()
        .help("A second, independent agent reviews this question and its choices and gives an opinion")
    }

    var chips: some View {
        FlowRow(spacing: 8) {
            advisorCard
            let ask = "What would you pick, and why?"
            Button { call.sendChat(i, ask) } label: {
                Text(ask).padding(.horizontal, 12).padding(.vertical, 6).overlay(Capsule().stroke(T.border)).contentShape(Capsule()).hoverTint(14)
            }.buttonStyle(.plain).pointer()
        }
    }

    var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            AttachArea(call: call, key: "q\(i).chat", text: $call.q[i].input,
                       placeholder: "Ask about this question · /note text drafts a note · Enter to send",
                       minHeight: 96, maxHeight: 320, submitOnEnter: true) { if !call.runSlash(i, call.q[i].input) { call.sendChat(i, call.q[i].input) } }
            if busy {
                Button { call.stopChat() } label: {
                    Image(systemName: "stop.fill").font(.system(size: 13)).frame(width: 38, height: 38)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color(NSColor.controlBackgroundColor)))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(T.border))
                        .contentShape(RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).pointer().help("Stop the answer")
            }
            sendButton
        }
        .padding(12)
        .disabled(!call.live)
    }
}

extension ChatPane {
    var canSend: Bool {
        let key = "q\(i).chat"
        return !call.q[i].input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !(call.attachments[key] ?? []).isEmpty || !(call.pastes[key] ?? []).isEmpty
    }

    var sendButton: some View {
        Button { if !call.runSlash(i, call.q[i].input) { call.sendChat(i, call.q[i].input) } } label: {
            Image(systemName: "arrow.up").font(.system(size: 14, weight: .bold)).frame(width: 38, height: 38)
                .foregroundColor(T.inkText)
                .background(RoundedRectangle(cornerRadius: 10).fill(T.ink))
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain).pointer(active: canSend).opacity(canSend ? 1 : 0.35)
        .disabled(!canSend).help("Send (Enter)")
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
                    HStack(spacing: 4) { Text(paste.label); Image(systemName: open.on ? "chevron.up" : "chevron.down") }
                }.buttonStyle(.plain).pointer()
                if let r = onRemove { Button(action: r) { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).pointer() }
            }
            .font(.callout).padding(.horizontal, 8).padding(.vertical, 4)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(T.border))
            if open.on {
                ScrollView { Text(paste.text).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(8) }
                    .frame(maxHeight: 200).background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.07)))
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
        VStack(alignment: .trailing, spacing: 4) {
            Text("You · \(hhmm(msg.time))").font(.caption).foregroundColor(T.muted)
            HStack(alignment: .top, spacing: 8) {
                Spacer(minLength: 40)
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(msg.images, id: \.self) { p in
                        if let img = NSImage(contentsOfFile: p) {
                            Image(nsImage: img).resizable().scaledToFit().frame(maxWidth: 220, maxHeight: 140)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .onTapGesture { call.bigImage = p }.pointer()
                        }
                    }
                    if !msg.text.isEmpty { Text(msg.text).textSelection(.enabled) }
                    ForEach(msg.pasted) { p in PasteChip(paste: p).colorScheme(.dark) }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .foregroundColor(T.inkText)
                .background(RoundedRectangle(cornerRadius: 16).fill(T.ink))
                Image(systemName: "person.fill").frame(width: 28, height: 28)
                    .foregroundColor(T.inkText).background(Circle().fill(T.ink))
            }
        }.frame(maxWidth: .infinity, alignment: .trailing)
    }

    var theirs: some View {
        let (shown, pick) = splitPick(msg.text, call: call)
        return VStack(alignment: .leading, spacing: 4) {
            Text(msg.live ? "Assistant · writing…" : "Assistant · \(hhmm(msg.time))").font(.caption).foregroundColor(T.muted)
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "sparkle").frame(width: 28, height: 28).overlay(Circle().stroke(T.border))
                VStack(alignment: .leading, spacing: 6) {
                    bubble(shown)
                    if !msg.live && !msg.failed && !msg.text.isEmpty {
                        FlowRow(spacing: 6) {
                            small("Copy", "doc.on.doc") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(shown, forType: .string)
                            }
                            if call.live {
                                small(added ? "Added to note" : "Add to note", added ? "checkmark" : "square.and.pencil") {
                                    let n = call.q[i].note
                                    let add = noteSection(shown) ?? shown
                                    call.q[i].note = n.isEmpty ? add : n + "\n" + add
                                    call.noteTyped(i)
                                    call.cueNote(i, "Added to the note for Q\(i + 1)")
                                    withAnimation(Motion.quick) { addedFlag.on = true }
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [addedFlag] in withAnimation(Motion.quick) { addedFlag.on = false } }
                                }.foregroundColor(added ? T.accent : T.ink)
                            }
                            if call.live, labs.enabled.contains(.checkClaim), !call.chatBusy { small("Verify", "checkmark.seal") { call.verifyReply(i, shown) } }
                            if call.live, let p = pick { pickButton(p) }
                        }
                        if labs.enabled.contains(.confidence), let b = splitReply(msg.text).block { ConfidenceView(call: call, i: i, block: b) }
                        if call.live, labs.enabled.contains(.chips), call.threads[i].last(where: { !$0.mine && $0.action == nil })?.id == msg.id {
                            let chips = replyChips(splitReply(msg.text).block)
                            if !chips.isEmpty { ReplyChipsView(call: call, i: i, chips: chips) }
                        }
                    }
                }
                Spacer(minLength: 20)
            }
        }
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
            HStack(spacing: 4) { Image(systemName: done ? "checkmark" : "checkmark.circle"); Text(done ? "Selected: \(names)" : "Select \(names)").lineLimit(1) }
                .font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 3)
                .foregroundColor(T.accent)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(T.accent.opacity(0.6)))
        }.buttonStyle(.plain).disabled(done).pointer(active: !done)
    }

    @ViewBuilder func bubble(_ shown: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if shown.isEmpty {
                Text(msg.tool ?? "Thinking…").italic().foregroundColor(T.muted)
            } else if msg.failed {
                Text(msg.text).foregroundColor(.red)
            } else {
                MarkdownView(text: shown, linkRoot: !msg.live && labs.enabled.contains(.evidenceLinks) ? call.request.cwd : nil)
            }
            if msg.live && !shown.isEmpty {
                TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                    Text("▌").opacity(Int(ctx.date.timeIntervalSince1970 * 2) % 2 == 0 ? 1 : 0.1)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(T.border))
    }

    func small(_ title: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) { Image(systemName: icon); Text(title) }
                .font(.caption).padding(.horizontal, 8).padding(.vertical, 3)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(T.border)).hoverTint(6)
        }.buttonStyle(.plain).pointer()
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
            HStack(spacing: 6) {
                Image(systemName: "cpu")
                Text("\(shownModel) · \(prefs.effort.capitalized)").lineLimit(1)
                Image(systemName: "chevron.down").font(.caption)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(T.border))
            .contentShape(RoundedRectangle(cornerRadius: 8))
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
            HStack(alignment: .top, spacing: 6) {
                VStack(spacing: 2) {
                    ForEach(Prefs.models, id: \.id) { m in
                        PickerRow(title: m.name, checked: current == m.id, lit: st.hot == m.id, chevron: true) {
                            if auto, let c = call { c.modelOverride = m.id } else { prefs.model = m.id }
                            st.open = false
                        } hover: { if $0 { st.hot = m.id } }
                    }
                }.frame(width: 150)
                Rectangle().fill(T.border).frame(width: 1)
                VStack(spacing: 2) {
                    ForEach(Prefs.efforts, id: \.self) { e in
                        PickerRow(title: e.capitalized, checked: current == st.hot && prefs.effort == e, lit: false, chevron: false) {
                            if auto, let c = call { c.modelOverride = st.hot } else { prefs.model = st.hot }
                            prefs.effort = e; st.open = false
                        } hover: { _ in }
                    }
                }.frame(width: 118)
            }
            Text("Applies from your next message").font(.caption).foregroundColor(T.muted).padding(.horizontal, 10)
        }.padding(8).fixedSize()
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
                Image(systemName: "checkmark").font(.caption.weight(.semibold)).opacity(checked ? 1 : 0).frame(width: 12)
                Text(title).lineLimit(1).fixedSize()
                Spacer(minLength: 8)
                if chevron { Image(systemName: "chevron.right").font(.caption2).foregroundColor(T.muted) }
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 6).fill(over.on || lit ? T.faint : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).pointer()
        .onHover { over.on = $0; hover($0) }
    }
}
