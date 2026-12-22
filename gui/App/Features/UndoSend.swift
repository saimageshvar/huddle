import SwiftUI

/// Holds every answer for a few seconds, like unsend in mail.
final class UndoSend: LabFeature {
    let title = "Undo send"
    let blurb = "After you send, dismiss or send back, a short countdown lets you take it back. Esc takes it back too, and pressing send again skips the wait. Change your answer and it is not sent."
    let group = LabGroup.send
    let holdOrder = 100

    static var seconds = 5.0

    func holds(_ store: Store, _ call: CallModel, _ r: Response) -> Bool {
        let st = call.lab(Outgoing.self)
        if st.response?.fingerprint == r.fingerprint { st.stop(); return false }
        st.start(r, after: UndoSend.seconds, changed: { [weak call] in r.kind == "answer" && call?.answerResponse().fingerprint != r.fingerprint }) { [weak store, weak call] in
            guard let store, let call else { return }
            store.release(self, call, r)
        } onChanged: { [weak call] in call?.flash = "You changed the answer, so it was not sent." }
        return true
    }

    /// Esc takes it back.
    func key(_ app: AppDelegate, _ e: NSEvent) -> Bool {
        guard e.keyCode == 53, e.window === app.window, let st = app.store.current?.lab(Outgoing.self), st.response != nil else { return false }
        st.stop()
        return true
    }

    /// Quitting is not an Undo: what was already sent goes out now.
    func quitting(_ store: Store) {
        for c in store.calls { let st = c.lab(Outgoing.self); if let r = st.response { st.stop(); store.release(self, c, r) } }
    }

    func left(_ store: Store, _ call: CallModel) { call.lab(Outgoing.self).stop() }

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .window(let s, let c) = slot else { return nil }
        return AnyView(UndoBar(store: s, call: c, st: c.lab(Outgoing.self), feature: self))
    }
}

final class Outgoing: LabState {
    @Published var response: Response?
    @Published var due = Date()
    private var timer: Timer?

    func start(_ r: Response, after s: Double, changed: @escaping () -> Bool, fire: @escaping () -> Void, onChanged: @escaping () -> Void) {
        stop()
        response = r
        due = Date().addingTimeInterval(s)
        timer = Timer.scheduledTimer(withTimeInterval: s, repeats: false) { [weak self] _ in
            self?.stop()
            if changed() { onChanged() } else { fire() }
        }
    }

    func stop() { timer?.invalidate(); timer = nil; if response != nil { withAnimation(Motion.quick) { response = nil } } }
}

struct UndoBar: View {
    let store: Store
    let call: CallModel
    @ObservedObject var st: Outgoing
    let feature: UndoSend
    var body: some View {
        if let r = st.response {
            VStack {
                Spacer()
                HStack(spacing: 14) {
                    TimelineView(.periodic(from: .now, by: 0.1)) { t in
                        let left = max(0, st.due.timeIntervalSince(t.date))
                        HStack(spacing: 10) {
                            ZStack {
                                Circle().stroke(Color.white.opacity(0.3), lineWidth: 3)
                                Circle().trim(from: 0, to: left / UndoSend.seconds).stroke(Color.white, style: StrokeStyle(lineWidth: 3, lineCap: .round)).rotationEffect(.degrees(-90))
                            }.frame(width: 18, height: 18)
                            Text((r.kind == "answer" ? "Sending" : r.kind == "dismiss" ? "Dismissing" : "Sending back") + " in \(Int(left.rounded(.up)))").monospacedDigit()
                        }
                    }
                    Button { st.stop() } label: { Text("Undo").fontWeight(.bold).underline() }.buttonStyle(.plain).pointer()
                    Button { st.stop(); store.release(feature, call, r) } label: { Text("Send now") }.buttonStyle(.plain).pointer()
                }
                .foregroundColor(.white).padding(.horizontal, 18).padding(.vertical, 11)
                .background(Capsule().fill(Color.black.opacity(0.85))).padding(.bottom, 64)
            }.transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
