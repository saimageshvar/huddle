import SwiftUI

func testCommandPalette() {
    turnOn("CommandPalette")
    expect(fuzzy("snd", "Send answers") != nil && fuzzy("xyz", "Send answers") == nil, "letters in order")
    expect(fuzzy("send", "Send answers")! > fuzzy("send", "Resend the endless note")!, "a word start wins")
    let app = AppDelegate(); app.window = NSWindow()
    let (a, _) = openCall(app.store)
    let (b, _) = openCall(app.store, makeRequest(session: "b", title: "Checkout page"))
    let f = labFeatures.first { $0.id == "CommandPalette" }!, st = PaletteState.shared
    expect(!f.key(app, keyPress(app.window, 125, "")), "closed: keys pass through")
    expect(f.key(app, keyPress(app.window, 40, "k", .command)) && st.open, "⌘K opens it")
    st.query = "memory"
    expect(st.shown.first?.title == "Pick 2. In memory", "finds an option: \(st.shown.first?.title ?? "")")
    shot("palette", RootView(store: app.store))
    _ = f.key(app, keyPress(app.window, 36, "\r"))
    expect(a.answerText(0) == "In memory" && !st.open, "Return runs it and closes")
    _ = f.key(app, keyPress(app.window, 40, "k", .command))
    st.query = "chckout"
    _ = f.key(app, keyPress(app.window, 36, "\r"))
    expect(app.store.selected == b.id, "jumps to a session")
    _ = f.key(app, keyPress(app.window, 40, "k", .command))
    st.query = "precedent"
    st.runSelected()
    expect(Labs.on(.precedent), "switches a lab on")
}
