import SwiftUI

/// Holds the window back while you are typing in another app, so a new question never lands under your hands.
final class WaitForPause: LabFeature {
    let title = "Wait for a pause"
    let blurb = "A new question does not jump in front while you are typing in another app. You hear the chime, and the window comes up once your hands rest for two seconds."
    let group = LabGroup.inbox

    static let rest = 2.0, longest = 45.0
    static var idle: () -> Double = {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
    }
    private var since: Date?
    private weak var app: AppDelegate?

    func holdsRaise(_ app: AppDelegate) -> Bool {
        self.app = app
        guard !NSApp.isActive, WaitForPause.idle() < WaitForPause.rest else { since = nil; return false }
        if let s = since, Date().timeIntervalSince(s) > WaitForPause.longest { since = nil; return false }
        since = since ?? Date()
        return true
    }

    func tick(_ store: Store) {
        guard since != nil else { return }
        if store.waiting == 0 { since = nil } else { app?.raise() }
    }
}
