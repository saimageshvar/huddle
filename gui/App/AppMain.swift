import SwiftUI
import AppKit
import Combine

/// Without this the click that raises a background window is swallowed, so the first click on an option does nothing.
final class FirstMouseHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Moves the caret into the named text field once SwiftUI has put it on screen.
func focusField(_ key: String) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
        guard let w = NSApp.keyWindow, let f = AppDelegate.field(key, in: w.contentView) else { return }
        w.makeFirstResponder(f)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let store = Store()
    var window: NSWindow!
    var settingsWindow: NSWindow?
    var server: SocketServer!
    var status: NSStatusItem!
    var bag = Set<AnyCancellable>()
    var keyMonitor: Any?
    var blinkTimer: Timer?
    var blinkOn = false
    var lastSwitch = Date.distantPast
    var armed: (UUID, Date)?
    var escArmed: (UUID, Date)?

    private static let digitKeys: [UInt16: Int] = [18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9,
                                                   83: 1, 84: 2, 85: 3, 86: 4, 87: 5, 88: 6, 89: 7, 91: 8, 92: 9]

    /// The answering keys. Single keys fire only while no text box is being edited, the call is live and no overlay is open; ⌘↩ and Esc work from anywhere.
    func mainlineKey(_ e: NSEvent) -> Bool {
        guard e.window === window, window.isKeyWindow, window.attachedSheet == nil, let call = store.current,
              e.modifierFlags.intersection([.option, .control]).isEmpty else { return false }
        let cmd = e.modifierFlags.contains(.command)
        let editor = window.firstResponder as? NSTextView
        let editing = editor?.isEditable == true
        let isReturn = e.keyCode == 36 || e.keyCode == 76
        if e.keyCode == 53 && !cmd { return escape(call, editing ? editor : nil) }
        if isReturn && cmd { return commandReturn(call) }
        guard !cmd, !e.modifierFlags.contains(.shift), !editing, call.live, !call.sendBackOpen, call.bigImage == nil,
              !(window.firstResponder is NSControl) else { return false }
        let t = call.tab, n = call.q.count
        if let d = Self.digitKeys[e.keyCode] {
            guard !e.isARepeat else { return true }
            if t == n {
                if !call.single, d <= n { animate { call.tab = d - 1 } }
                return true
            }
            return call.keyHandlers[t]?("pick:\(d - 1)") ?? false
        }
        let ch = e.charactersIgnoringModifiers?.lowercased() ?? ""
        let step = e.keyCode == 124 || ch == "]" ? 1 : e.keyCode == 123 || ch == "[" ? -1 : 0
        if step != 0 {
            let to = min(max(t + step, 0), call.single ? 0 : n)
            if to != t { animate { call.tab = to } }
            return true
        }
        if isReturn { return returnKey(call, e) }
        guard t < n else { return false }
        switch e.keyCode {
        case 126: return call.keyHandlers[t]?("up") ?? false
        case 125: return call.keyHandlers[t]?("down") ?? false
        case 49: return call.keyHandlers[t]?("space") ?? false
        default: break
        }
        switch ch {
        case "n":
            call.noteOpen.insert(t)
            reveal(questionPane: true, call)
            focusField("q\(t).note")
            return true
        case "c":
            reveal(questionPane: false, call)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [window] in
                if let w = window, let f = Self.field("q\(t).chat", in: w.contentView) { w.makeFirstResponder(f) }
            }
            return true
        case "p": return call.keyHandlers[t]?("preview") ?? false
        default: return false
        }
    }

    func reveal(questionPane: Bool, _ call: CallModel) {
        let l = LayoutState.shared
        if questionPane && l.questionCollapsed { animate { l.questionCollapsed = false } }
        if !questionPane && l.chatCollapsed { animate { l.chatCollapsed = false }; call.unread = 0 }
    }

    func escape(_ call: CallModel, _ editor: NSTextView?) -> Bool {
        if let ed = editor, ed.hasMarkedText() { return false }
        if call.bigImage != nil { call.bigImage = nil; return true }
        if call.sendBackOpen { animate { call.sendBackOpen = false }; return true }
        if editor != nil { window.makeFirstResponder(window.contentView); return true }
        guard call.live else { return false }
        if let a = escArmed, a.0 == call.id, Date().timeIntervalSince(a.1) < 3 {
            escArmed = nil
            store.respond(call, Response(kind: "dismiss", answers: nil, annotations: nil, reason: nil))
        } else {
            escArmed = (call.id, Date())
            call.flash = "Press Esc again to dismiss this question"
        }
        return true
    }

    /// Picks the highlighted choice if nothing is picked, then moves on; on the last question it sends only a complete answer.
    func returnKey(_ call: CallModel, _ e: NSEvent) -> Bool {
        guard !e.isARepeat, Date().timeIntervalSince(lastSwitch) > 0.4 else { return true }
        let t = call.tab
        if t == call.q.count {
            if call.skippedCount == 0 { store.respond(call, call.answerResponse()) }
            else { call.flash = "\(call.skippedCount) unanswered. ⌘↩ sends anyway." }
            return true
        }
        if call.q[t].picked.isEmpty, let f = call.kbFocus[t] { _ = call.keyHandlers[t]?("pick:\(f)") }
        guard call.answered(t) else {
            call.flash = call.q[t].picked.isEmpty ? "Pick an option first (1-9). ⌘↩ sends unanswered." : "Type your answer first. ⌘↩ sends unanswered."
            return true
        }
        if call.single { store.respond(call, call.answerResponse()) } else { animate { call.tab = t + 1 } }
        return true
    }

    /// Sends everything. Unanswered questions need a second press within 5 seconds, so a stray press cannot send a blank answer.
    func commandReturn(_ call: CallModel) -> Bool {
        if call.sendBackOpen {
            if call.live, let r = call.sendBackResponse() { store.respond(call, r) } else { call.flash = "Add a reason to send back" }
            return true
        }
        guard call.live, call.bigImage == nil, Date().timeIntervalSince(lastSwitch) > 0.4 else { return true }
        let skipped = call.skippedCount
        if skipped == 0 || (armed?.0 == call.id && Date().timeIntervalSince(armed!.1) < 5) {
            armed = nil
            store.respond(call, call.answerResponse())
            return true
        }
        armed = (call.id, Date())
        if !call.single && call.tab != call.q.count { animate { call.tab = call.q.count } }
        call.flash = "\(skipped) unanswered. Press ⌘↩ again to send anyway."
        return true
    }

    static let silent = ProcessInfo.processInfo.environment["HUDDLE_SILENT"] == "1"

    /// Brings the window forward without taking the keyboard, unless a lab asks to wait.
    func raise() {
        guard !Labs.shared.active.contains(where: { $0.holdsRaise(self) }) else { return }
        NSApp.setActivationPolicy(.regular)
        window.orderFrontRegardless()
    }

    static func field(_ key: String, in v: NSView?) -> PlaceholderTextView? {
        guard let v else { return nil }
        if let t = v as? PlaceholderTextView, t.key == key { return t }
        for s in v.subviews { if let t = field(key, in: s) { return t } }
        return nil
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        signal(SIGPIPE, SIG_IGN)
        if let u = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"), let img = NSImage(contentsOf: u) { NSApp.applicationIconImage = img }
        switch ProcessInfo.processInfo.environment["HUDDLE_APPEARANCE"] {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }
        DispatchQueue.global().async { SideAgent.reapStale() }
        server = SocketServer(store: store)
        guard server.start() else { NSApp.terminate(nil); return }

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Huddle"
        window.backgroundColor = T.pageNS
        window.minSize = NSSize(width: 1000, height: 560)
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.contentView = FirstMouseHostingView(rootView: RootView(store: store))
        window.center()

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        store.onChange = { [weak self] in self?.refreshStatus() }
        store.onArrival = { [weak self] in
            if !Self.silent { NSSound(named: "Glass")?.play() }
            self?.raise()
        }
        store.onNag = { [weak self] in
            if !Self.silent { NSSound(named: "Glass")?.play() }
            NSApp.setActivationPolicy(.regular)
            if NSApp.isActive == false { NSApp.requestUserAttention(.criticalRequest) }
            self?.raise()
        }
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.updateBlink() }
        }
        store.onEmpty = { [weak self] in self?.window.orderOut(nil); self?.updatePolicy() }
        store.$selected.dropFirst().sink { [weak self] _ in self?.lastSwitch = Date() }.store(in: &bag)
        LayoutState.shared.$zoomed.sink { [weak self] z in self?.window.title = z ? "Huddle · chat zoomed" : "Huddle" }.store(in: &bag)
        refreshStatus()
        if !CommandLine.arguments.contains("--quiet") { DispatchQueue.main.async { [weak self] in self?.openWindow() } }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            return Labs.shared.active.contains { $0.key(self, e) } || self.mainlineKey(e) ? nil : e
        }
        installEditMenu()
        pruneCalls()
    }

    /// An accessory app has no main menu, and without an Edit menu macOS never delivers ⌘C, ⌘V or ⌘Z to text fields.
    func installEditMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)
        let app = NSMenu(title: "Huddle")
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        app.addItem(settings)
        app.addItem(.separator())
        app.addItem(NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        app.addItem(NSMenuItem(title: "Quit Huddle", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = app
        let editItem = NSMenuItem()
        main.addItem(editItem)
        let edit = NSMenu(title: "Edit")
        func add(_ title: String, _ sel: Selector, _ key: String, shift: Bool = false) {
            let it = NSMenuItem(title: title, action: sel, keyEquivalent: key)
            if shift { it.keyEquivalentModifierMask = [.command, .shift] }
            edit.addItem(it)
        }
        add("Undo", Selector(("undo:")), "z")
        add("Redo", Selector(("redo:")), "z", shift: true)
        edit.addItem(.separator())
        add("Cut", #selector(NSText.cut(_:)), "x")
        add("Copy", #selector(NSText.copy(_:)), "c")
        add("Paste", #selector(NSText.paste(_:)), "v")
        add("Select All", #selector(NSText.selectAll(_:)), "a")
        editItem.submenu = edit
        NSApp.mainMenu = main
    }

    func pruneCalls() {
        let root = huddleHome + "/calls"
        for name in (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? [] {
            let p = root + "/" + name
            if let d = (try? FileManager.default.attributesOfItem(atPath: p))?[.modificationDate] as? Date, Date().timeIntervalSince(d) > 7 * 86400 {
                try? FileManager.default.removeItem(atPath: p)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openWindow()
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { sender.orderOut(nil); updatePolicy(); return false }

    /// A Dock icon and menu bar only while some window is showing, so Settings keeps focus when the inbox empties.
    func updatePolicy() {
        let visible = window.isVisible || settingsWindow?.isVisible == true
        NSApp.setActivationPolicy(visible ? .regular : .accessory)
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 640), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.title = "Huddle Settings"
            w.backgroundColor = T.pageNS
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.contentView = FirstMouseHostingView(rootView: SettingsView())
            w.center()
            settingsWindow = w
        }
        NSApp.setActivationPolicy(.regular)
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationWillTerminate(_ n: Notification) { store.quitAll(); unlink(socketPath) }

    /// The menu bar mark from mock 12: the letter H and the waiting count inside a rounded outline.
    func statusImage(_ n: Int, inverted: Bool = false) -> NSImage {
        let text = n > 0 ? "H \(n)" : "H"
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: NSColor.black]
        let size = (text as NSString).size(withAttributes: attrs)
        let img = NSImage(size: NSSize(width: ceil(size.width) + 14, height: 18), flipped: false) { r in
            let path = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1.5), xRadius: 5, yRadius: 5)
            path.lineWidth = 1.3
            NSColor.black.setStroke()
            path.stroke()
            if inverted {
                NSColor.black.setFill()
                path.fill()
                NSGraphicsContext.current?.compositingOperation = .destinationOut
            }
            (text as NSString).draw(at: NSPoint(x: 7, y: (r.height - size.height) / 2), withAttributes: attrs)
            return true
        }
        img.isTemplate = true
        return img
    }

    func rowTitle(_ left: String, _ right: String, bold: Bool = false, dimRight: Bool = true) -> NSAttributedString {
        let para = NSMutableParagraphStyle()
        para.tabStops = [NSTextTab(textAlignment: .right, location: 270)]
        let s = NSMutableAttributedString(string: left, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: bold ? .semibold : .regular), .paragraphStyle: para])
        if right.isEmpty { return s }
        s.append(NSAttributedString(string: "\t" + right, attributes: [.font: NSFont.systemFont(ofSize: 13),
                                                                       .foregroundColor: dimRight ? NSColor.secondaryLabelColor : NSColor.labelColor, .paragraphStyle: para]))
        return s
    }

    /// The mark flashes solid and hollow while a question waits and Huddle is not the frontmost app, so a buried window cannot be forgotten.
    func updateBlink() {
        let want = store.waiting > 0 && !NSApp.isActive
        if want && blinkTimer == nil {
            blinkTimer = Timer.scheduledTimer(withTimeInterval: 0.55, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.blinkOn.toggle()
                self.status.button?.image = self.statusImage(self.store.waiting, inverted: self.blinkOn)
            }
        } else if !want, blinkTimer != nil {
            blinkTimer?.invalidate()
            blinkTimer = nil
            blinkOn = false
            status.button?.image = statusImage(store.waiting)
        }
    }

    func refreshStatus() {
        status.button?.image = statusImage(store.waiting + store.watchAlerts, inverted: blinkOn)
        status.button?.title = ""
        updateBlink()
        let menu = NSMenu()
        let head = NSMenuItem()
        head.attributedTitle = rowTitle(store.waiting == 0 ? "Nothing waiting" : "\(store.waiting) waiting", "", bold: true)
        head.isEnabled = false
        menu.addItem(head)
        for c in store.calls {
            let item = NSMenuItem(title: c.sessionName, action: #selector(pick(_:)), keyEquivalent: "")
            item.attributedTitle = rowTitle(c.sessionName, callTime(c), dimRight: false)
            item.target = self
            item.representedObject = c.id
            menu.addItem(item)
        }
        for w in store.watches where w.alerting {
            let item = NSMenuItem(title: "⚠ \(w.title) may be ignoring your answer", action: #selector(openWindow), keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let open = NSMenuItem(title: "Open Huddle", action: #selector(openWindow), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let quit = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.attributedTitle = rowTitle("Quit", "")
        menu.addItem(quit)
        menu.delegate = self
        status.menu = menu
    }

    func callTime(_ c: CallModel) -> String {
        switch c.state {
        case .cancelled: return "Cancelled"
        default: return ""
        }
    }

    func menuWillOpen(_ menu: NSMenu) {
        for item in menu.items {
            guard let id = item.representedObject as? UUID, let c = store.calls.first(where: { $0.id == id }) else { continue }
            item.attributedTitle = rowTitle(c.sessionName, callTime(c), dimRight: false)
        }
    }

    @objc func pick(_ s: NSMenuItem) {
        store.selected = s.representedObject as? UUID
        openWindow()
    }

    func application(_ app: NSApplication, open urls: [URL]) {
        for u in urls where u.scheme == "huddle" {
            let session = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "session" }?.value
            store.reveal(session: session)
            openWindow()
        }
    }

    @objc func openWindow() {
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

#if !TESTING
@main
#endif
enum HuddleMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
