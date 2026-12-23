import SwiftUI

struct ReviewView: View {
    @ObservedObject var call: CallModel
    var body: some View {
        GeometryReader { geo in
            ScrollView { ReviewTable(call: call, width: min(geo.size.width, 940)).frame(maxWidth: .infinity, alignment: .leading) }
        }
    }
}

struct ReviewColumns {
    let question, answer, note: CGFloat
    static let gap: CGFloat = 16, link: CGFloat = 52
    init(_ width: CGFloat) {
        question = min(max(width * 0.215 - Self.gap, 118), 174)
        let rest = max(0, width - question - Self.link - 3 * Self.gap)
        answer = rest * 0.55
        note = rest - answer
    }
}

struct ReviewTable: View {
    @ObservedObject var call: CallModel
    let width: CGFloat
    var body: some View {
        let cols = ReviewColumns(width - 56)
        VStack(alignment: .leading, spacing: 0) {
            Text("Review your answers").type(.page).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text("This is what the agent will read. Edit anything before you send.").type(.body).foregroundColor(T.muted)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 4).padding(.bottom, call.visibleWarnings.isEmpty ? 0 : 14)
            FilledStack(spacing: 8) { ForEach(call.q.indices, id: \.self) { i in WarningList(call: call, i: i) } }
            HStack(spacing: ReviewColumns.gap) {
                Text("Question").frame(width: cols.question, alignment: .leading)
                Text("Your answer").frame(width: cols.answer, alignment: .leading)
                Text("Note for the agent").frame(width: cols.note, alignment: .leading)
            }.font(.system(size: 12, weight: .medium)).foregroundColor(T.muted).lineLimit(1).padding(.top, 22).padding(.bottom, 9)
            Hairline()
            ForEach(call.q.indices, id: \.self) { i in
                ReviewRow(call: call, i: i, cols: cols)
                Hairline()
            }
        }.padding(.horizontal, 28).padding(.top, 24).padding(.bottom, 16).frame(width: width, alignment: .leading)
    }
}

/// The line between table rows; the only line in the design.
struct Hairline: View {
    var body: some View { Rectangle().fill(T.line).frame(height: 1) }
}

struct ReviewRow: View {
    @ObservedObject var call: CallModel
    let i: Int
    let cols: ReviewColumns

    var body: some View {
        let editing = call.reviewEditing.contains(i), answered = call.answered(i)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: ReviewColumns.gap) {
                name(answered).frame(width: cols.question, alignment: .leading)
                answer(answered).frame(width: cols.answer, alignment: .leading)
                ReviewNote(call: call, i: i).frame(width: cols.note, alignment: .leading)
                LinkButton(title: editing ? "Done" : answered ? "Change" : "Answer") { animate { toggle() } }.fixedSize().frame(height: 21)
                    .frame(width: ReviewColumns.link, alignment: .trailing)
                    .accessibilityLabel("\(editing ? "Done with" : answered ? "Change" : "Answer") \(call.header(i))")
            }
            if editing { options.padding(.top, 10).transition(.opacity) }
        }.padding(.top, 9).padding(.bottom, 8)
    }

    func name(_ answered: Bool) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: answered ? "checkmark.circle" : "circle").font(.system(size: 14, weight: .semibold)).foregroundColor(answered ? T.done : T.knob)
                .contentTransition(.symbolEffect(.replace)).padding(.top, 9).accessibilityLabel(answered ? "Answered" : "Skipped")
            VStack(alignment: .leading, spacing: 1) {
                Text(call.header(i)).font(.system(size: 14, weight: .medium)).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                Text(call.request.questions[i].multiSelect ?? false ? "Choose any" : "Choose one").type(.meta).foregroundColor(T.muted)
            }
        }.help(call.request.questions[i].question)
    }

    @ViewBuilder func answer(_ answered: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if answered {
                let st = call.q[i], opts = call.request.questions[i].options
                ForEach(st.picked.filter { $0 < opts.count }.sorted(), id: \.self) { words(cleanLabel(opts[$0].label).0) }
                if st.picked.contains(opts.count) {
                    let own = st.other.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !own.isEmpty { words(own) }
                    PictureCount(n: call.imagePaths("q\(i).other").count)
                }
            } else {
                Tag(text: "Skipped", tint: .yellow).padding(.top, 1)
                Text("The agent will see this as unanswered.").type(.meta).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    func words(_ s: String) -> some View { Text(s).type(.option).foregroundColor(T.ink).fixedSize(horizontal: false, vertical: true) }

    var options: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(call.request.questions[i].options.indices, id: \.self) { ReviewOption(call: call, i: i, oi: $0) }
            OtherCard(call: call, i: i)
            FlowRow(spacing: 14, lineSpacing: 6) {
                LinkButton(title: "Clear answer") { animate { call.clear(i) } }
                LinkButton(title: "Open question for previews and chat") { animate { call.tab = i } }
            }.padding(.horizontal, 12).padding(.vertical, 6)
        }.padding(.horizontal, -12)
    }

    func toggle() {
        if call.reviewEditing.contains(i) { call.reviewEditing.remove(i) } else { call.reviewEditing.insert(i) }
    }
}

struct ReviewOption: View {
    @ObservedObject var call: CallModel
    let i: Int
    let oi: Int
    @StateObject private var hover = Flag()
    var body: some View {
        let (label, recommended) = cleanLabel(call.request.questions[i].options[oi].label)
        let on = call.q[i].picked.contains(oi)
        OptionRow(n: oi + 1, on: on, multi: call.request.questions[i].multiSelect ?? false, focused: false, name: label, recommended: recommended, pick: pick, hover: hover) {
            Text(label).type(.option).foregroundColor(T.ink).fixedSize(horizontal: false, vertical: true).padding(.vertical, 2)
            if recommended { Tag(text: "Recommended", tint: .green).padding(.top, 2) }
        }
        .onTapGesture(perform: pick)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(label)\(on ? ", selected" : "")")
    }

    func pick() { animate { call.select(i, oi) } }
}

struct PictureCount: View {
    let n: Int
    var body: some View {
        if n > 0 {
            HStack(spacing: 5) { Image(systemName: "photo"); Text("\(n) picture\(n == 1 ? "" : "s")") }.type(.meta).foregroundColor(T.muted)
        }
    }
}

/// The note as the agent will read it; a click turns it into a field in the same place.
struct ReviewNote: View {
    @ObservedObject var call: CallModel
    let i: Int
    @StateObject private var writing: Flag
    @StateObject private var hover = Flag()

    init(call: CallModel, i: Int, writing: Bool = false) {
        self.call = call; self.i = i
        _writing = StateObject(wrappedValue: Flag(writing))
    }

    var body: some View {
        let st = call.q[i], pictures = call.imagePaths("q\(i).note").count
        VStack(alignment: .leading, spacing: 4) {
            if writing.on {
                AttachArea(call: call, key: "q\(i).note", text: Binding(get: { call.q[i].note }, set: { call.q[i].note = $0; call.noteTyped(i) }),
                           placeholder: "Note for the agent", minHeight: 58)
                    .help("Anything the agent should know. Paste a picture with ⌘V.")
                FlowRow(spacing: 10) {
                    LinkButton(title: "Done") { animate { writing.on = false } }.accessibilityLabel("Done with the note")
                    if canDraft { DraftLink(call: call, i: i, action: draft) }
                    Slot(.note(call, i))
                }
            } else if !st.note.isEmpty || pictures > 0 {
                Button(action: write) {
                    VStack(alignment: .leading, spacing: 4) {
                        if !st.note.isEmpty { Text(st.note).type(.body).foregroundColor(T.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true) }
                        PictureCount(n: pictures)
                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        .background(RoundedRectangle(cornerRadius: 6).fill(hover.on ? T.side : Color.clear).padding(.horizontal, -8).padding(.vertical, -4))
                }.buttonStyle(.plain).pointer(.iBeam).help("Edit the note")
                    .accessibilityHint("Edit the note")
                    .onHover { h in withAnimation(Motion.quick) { hover.on = h } }
            } else if !st.drafting {
                FlowRow(spacing: 12) {
                    LinkButton(title: "Add note", action: write).accessibilityLabel("Add note to \(call.header(i))")
                    if canDraft { DraftLink(call: call, i: i, action: draft) }
                }.padding(.top, 2)
            }
            if st.drafting || st.drafted || st.draftStatus != nil { DraftLine(call: call, i: i, draft: draft) }
        }
    }

    var canDraft: Bool {
        let st = call.q[i]
        return !call.threads[i].isEmpty && !st.drafting && !st.drafted && st.draftStatus == nil
    }

    func write() {
        animate { writing.on = true }
        focusField("q\(i).note")
    }

    func draft() {
        let st = call.q[i]
        if st.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !st.noteEdited || confirmReplaceNote() { call.draftNote(i) }
    }
}

/// Observes the call so the sheet can fade and scale in and out (RootView only observes the store).
struct SendBackLayer: View {
    @ObservedObject var store: Store
    @ObservedObject var call: CallModel
    var body: some View {
        GeometryReader { geo in
            ZStack {
                if call.sendBackOpen {
                    T.dim.onTapGesture { }.transition(.opacity)
                    SendBackSheet(store: store, call: call, maxHeight: geo.size.height - 48)
                        .frame(width: min(560, geo.size.width - 48))
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }.allowsHitTesting(call.sendBackOpen)
    }
}

/// One line per question, a reason under each ticked one; the questions scroll, the buttons stay.
struct SendBackSheet: View {
    @ObservedObject var store: Store
    @ObservedObject var call: CallModel
    var maxHeight: CGFloat = 560

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Send questions back").font(.system(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text("Tick the ones that are wrong and say why. The agent will ask again.").type(.body).foregroundColor(T.muted)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 5).padding(.bottom, 8)
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(call.q.indices, id: \.self) { i in row(i).id(i) }
                    }
                }
                .frame(maxHeight: max(80, maxHeight - 176)).fixedSize(horizontal: false, vertical: true)
                .onChange(of: call.q.map(\.flagged)) { [was = call.q.map(\.flagged)] now in
                    guard let i = now.indices.first(where: { now[$0] && !was[$0] }) else { return }
                    DispatchQueue.main.async { withAnimation(Motion.quick) { scroll.scrollTo(i) } }
                }
            }
            let response = call.sendBackResponse()
            HStack(spacing: 8) {
                Text(response == nil ? "Add a reason to send back. Your other answers go back too." : "Your other answers go back too.")
                    .type(.meta).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                TextButton(title: "Cancel") { animate { call.sendBackOpen = false } }.fixedSize()
                PrimaryButton(title: "Send back", enabled: response != nil) {
                    if let r = response { store.respond(call, r) }
                }.fixedSize().help("⌘↩")
            }.padding(.top, 11)
        }
        .padding(.horizontal, 26).padding(.vertical, 22)
        .background(RoundedRectangle(cornerRadius: 12).fill(T.pop).floating())
        .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
    }

    @ViewBuilder func row(_ i: Int) -> some View {
        let on = call.q[i].flagged
        let question = call.request.questions[i].question.split(separator: "\n").first.map(String.init) ?? ""
        VStack(alignment: .leading, spacing: 0) {
            Button { animate { call.q[i].flagged.toggle() } } label: {
                HStack(spacing: 10) {
                    Marker(on: on, multi: true)
                    Text(call.header(i)).font(.system(size: 14, weight: .medium)).foregroundColor(T.ink).layoutPriority(1)
                    Text(inlineMarkdown(question)).font(.system(size: 13)).foregroundColor(T.muted).frame(minWidth: min(80, CGFloat(question.count) * 5), alignment: .leading)
                    Spacer(minLength: 0)
                }.lineLimit(1).truncationMode(.tail).frame(height: 35).contentShape(Rectangle())
            }.buttonStyle(.plain).pointer().help(question)
            .accessibilityLabel("Send back \(call.header(i)): \(question)")
            .accessibilityAddTraits(on ? .isSelected : [])
            if on {
                VStack(alignment: .leading, spacing: 9) {
                    BoxedTextArea(text: $call.q[i].reason, placeholder: "What is wrong with the question?", minHeight: 78, autofocus: true)
                    if call.q[i].drafting {
                        HStack(spacing: 6) { ProgressView().controlSize(.mini); Text("Drafting…").type(.meta).foregroundColor(T.muted) }
                    } else if !call.threads[i].isEmpty { LinkButton(title: "Draft from my discussion") { call.draftReason(i) } }
                }.padding(.leading, 28).padding(.top, 6).padding(.bottom, 9).transition(.opacity)
            }
        }
    }
}
