import SwiftUI

/// Puts a question aside until a time you choose; the agent keeps waiting.
struct Snooze: LabFeature {
    let title = "Snooze"
    let blurb = "Put a question aside for 15 minutes, an hour, or until the morning. It stops counting, nagging and blinking, then comes back like new. The agent keeps waiting; after an hour or more, your answer tells it how long, so it checks what changed."
    let group = LabGroup.inbox

    func silences(_ call: CallModel) -> Bool { call.lab(SnoozeState.self).until != nil }

    func order(_ calls: [CallModel]) -> [CallModel] { calls.filter { !silences($0) } + calls.filter { silences($0) } }

    func tick(_ store: Store) {
        for c in store.calls where c.live {
            let st = c.lab(SnoozeState.self)
            if let u = st.until, u <= Date() { wake(store, c) }
        }
    }

    func put(_ store: Store, _ c: CallModel, until: Date) {
        let st = c.lab(SnoozeState.self)
        st.until = until
        st.since = st.since ?? Date()
        if store.selected == c.id, let next = store.ordered.first(where: { $0.live && !$0.silenced }) { store.selected = next.id }
        store.objectWillChange.send()
        store.onChange?()
    }

    func wake(_ store: Store, _ c: CallModel, loud: Bool = true) {
        c.lab(SnoozeState.self).until = nil
        c.lastAlert = Date()
        store.objectWillChange.send()
        store.onChange?()
        guard loud else { return }
        if store.current?.live != true || store.current?.silenced == true { store.selected = c.id }
        store.onArrival?()
    }

    func amend(_ call: CallModel, _ r: Response) -> Response {
        guard r.kind == "answer", let since = call.lab(SnoozeState.self).since, let line = Self.waited(Date().timeIntervalSince(since)),
              let i = call.q.indices.first(where: { call.answered($0) }) else { return r }
        var r = r
        r.addNote(line, to: call.request.questions[i].question)
        return r
    }

    static func waited(_ seconds: Double) -> String? {
        let h = Int((seconds / 3600).rounded())
        guard seconds >= 3600 else { return nil }
        return "I put this question off for about \(h) hour\(h == 1 ? "" : "s"). Before you go on, check that what you based it on has not changed (branch, files, running jobs)."
    }

    static func morning(_ now: Date = Date()) -> Date {
        Calendar.current.nextDate(after: now, matching: DateComponents(hour: 9, minute: 0), matchingPolicy: .nextTime) ?? now.addingTimeInterval(12 * 3600)
    }

    func view(_ slot: LabSlot) -> AnyView? {
        switch slot {
        case .header(let s, let c) where c.live: return AnyView(SnoozeMenu(store: s, call: c, st: c.lab(SnoozeState.self), feature: self))
        case .inboxRow(let s, let c) where c.live: return AnyView(SnoozeLine(store: s, call: c, st: c.lab(SnoozeState.self), feature: self))
        default: return nil
        }
    }
}

final class SnoozeState: LabState {
    @Published var until: Date?
    /// When it was first put aside; kept after waking.
    var since: Date?
}

struct SnoozeMenu: View {
    let store: Store
    let call: CallModel
    @ObservedObject var st: SnoozeState
    let feature: Snooze
    @StateObject private var open = Flag()
    var body: some View {
        HeaderButton(title: st.until == nil ? "Snooze" : "Wake", icon: st.until == nil ? "moon" : "sun.max",
                     help: st.until.map { "Snoozed until \(hhmm($0))" } ?? "Put this question aside for a while") {
            if st.until != nil { feature.wake(store, call, loud: false) } else { open.on = true }
        }
        .popover(isPresented: Binding(get: { open.on }, set: { open.on = $0 }), arrowEdge: .bottom) {
            SnoozePanel { open.on = false; feature.put(store, call, until: $0) }.background(T.pop)
        }
    }
}

struct SnoozePanel: View {
    let pick: (Date) -> Void
    var body: some View {
        let morning = Snooze.morning()
        VStack(alignment: .leading, spacing: 0) {
            item("15 minutes", Date().addingTimeInterval(900))
            item("1 hour", Date().addingTimeInterval(3600))
            item(Calendar.current.isDateInToday(morning) ? "This morning" : "Tomorrow morning", morning)
            Text("The agent keeps waiting until you answer. After an hour or more, your answer tells it how long.")
                .type(.tiny).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 6)
        }.padding(6).frame(width: 248)
    }

    func item(_ t: String, _ d: Date) -> some View { SnoozeItem(title: t, time: hhmm(d)) { pick(d) } }
}

struct SnoozeItem: View {
    let title: String
    let time: String
    let action: () -> Void
    @StateObject private var hover = Flag()
    var body: some View {
        Button(action: action) {
            HStack { Text(title).font(.system(size: 13, weight: .medium)).foregroundColor(T.ink); Spacer(); Text(time).font(.system(size: 12).monospacedDigit()).foregroundColor(T.muted) }
                .padding(.horizontal, 10).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 6).fill(hover.on ? T.fill : Color.clear)).contentShape(Rectangle())
        }.buttonStyle(.plain).pointer()
        .onHover { h in withAnimation(Motion.quick) { hover.on = h } }
    }
}

/// The second line of a snoozed row; Wake sits between the two lines, in room the row leaves for it.
struct SnoozeLine: View {
    let store: Store
    let call: CallModel
    @ObservedObject var st: SnoozeState
    let feature: Snooze
    static let wakeRoom: CGFloat = 42
    var body: some View {
        if let u = st.until {
            Text("Until \(hhmm(u))").font(.system(size: 11)).foregroundColor(T.muted).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .trailing) { LinkButton(title: "Wake") { feature.wake(store, call, loud: false) }.fixedSize().offset(y: -9) }
        }
    }
}
