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
        LabButton(title: st.until == nil ? "Snooze" : "Wake", icon: st.until == nil ? "moon.zzz" : "sun.max") {
            if st.until != nil { feature.wake(store, call, loud: false) } else { open.on = true }
        }
        .popover(isPresented: Binding(get: { open.on }, set: { open.on = $0 }), arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                item("15 minutes", Date().addingTimeInterval(900))
                item("1 hour", Date().addingTimeInterval(3600))
                item("Until 9:00", Snooze.morning())
                Text("The agent keeps waiting and does nothing until you answer. After an hour or more, your answer tells it how long.")
                    .font(.caption).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 10).padding(.vertical, 6)
            }.padding(8).frame(width: 230)
        }
    }

    func item(_ t: String, _ d: Date) -> some View {
        Button { open.on = false; feature.put(store, call, until: d) } label: {
            HStack { Text(t); Spacer(); Text(hhmm(d)).foregroundColor(T.muted) }.padding(.horizontal, 10).padding(.vertical, 6).contentShape(Rectangle()).hoverTint(6)
        }.buttonStyle(.plain).pointer()
    }
}

struct SnoozeLine: View {
    let store: Store
    let call: CallModel
    @ObservedObject var st: SnoozeState
    let feature: Snooze
    var body: some View {
        if let u = st.until {
            HStack(spacing: 5) {
                Image(systemName: "moon.zzz"); Text("Until \(hhmm(u))")
                Text("·")
                LinkButton(title: "Wake") { feature.wake(store, call, loud: false) }
            }.font(.callout).foregroundColor(T.muted)
        }
    }
}
