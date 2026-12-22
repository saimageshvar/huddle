import SwiftUI

/// Sorts the inbox so quick questions come first and the longest wait leads each group.
struct QuickFirst: LabFeature {
    let title = "Quick ones first"
    let blurb = "Sorts the inbox: short, low-stakes questions on top so a few agents get moving in seconds, then the ones that need thought. Each row says which it is and how long it has waited."
    let group = LabGroup.inbox

    func order(_ calls: [CallModel]) -> [CallModel] {
        func rank(_ c: CallModel) -> Int { !c.live ? 2 : c.looksSimple ? 0 : 1 }
        return calls.enumerated().sorted { a, b in
            rank(a.element) != rank(b.element) ? rank(a.element) < rank(b.element) : a.offset < b.offset
        }.map { $0.element }
    }

    static func wait(_ s: TimeInterval) -> String { s < 60 ? "just now" : s < 3600 ? "\(Int(s / 60)) min" : "\(Int(s / 3600)) h \(Int(s / 60) % 60) min" }

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .inboxRow(_, let c) = slot, c.live else { return nil }
        return AnyView(TimelineView(.periodic(from: .now, by: 30)) { t in
            HStack(spacing: 6) {
                Label(c.looksSimple ? "Quick" : "Needs thought", systemImage: c.looksSimple ? "bolt.fill" : "brain")
                    .foregroundColor(c.looksSimple ? T.done : T.note)
                Text("· " + QuickFirst.wait(t.date.timeIntervalSince(c.arrival))).foregroundColor(T.muted)
            }.font(.caption)
        })
    }
}
