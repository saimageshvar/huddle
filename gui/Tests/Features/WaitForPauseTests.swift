import AppKit

func testWaitForPause() {
    turnOn("WaitForPause")
    let app = AppDelegate()
    app.window = NSWindow(contentRect: .init(x: -4000, y: -4000, width: 10, height: 10), styleMask: .borderless, backing: .buffered, defer: false)
    let f = labFeatures.first { $0.id == "WaitForPause" }!
    _ = openCall(app.store)
    WaitForPause.idle = { 0.3 }
    expect(f.holdsRaise(app), "typing holds the window back")
    WaitForPause.idle = { 5 }
    expect(!f.holdsRaise(app), "a rest lets it through")
    WaitForPause.idle = { 0.3 }
    _ = f.holdsRaise(app)
    f.tick(app.store)
    expect(!app.window.isVisible, "still typing: no window")
    WaitForPause.idle = { 5 }
    f.tick(app.store)
    expect(app.window.isVisible, "the window comes up after the pause")
    app.window.orderOut(nil)
}
