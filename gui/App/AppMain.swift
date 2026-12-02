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
    var server: SocketServer!
    var status: NSStatusItem!
    var bag = Set<AnyCancellable>()
    var keyMonitor: Any?
    var blinkTimer: Timer?
    var blinkOn = false

    /// Up/Down/Space drive the choices and Tab flips between the question pane and the chat box, with no click needed first.
    func mainlineKey(_ e: NSEvent) -> Bool {
        guard e.window === window, window.isKeyWindow, window.attachedSheet == nil,
              e.modifierFlags.intersection([.command, .option, .control]).isEmpty,
              let call = store.current, !call.sendBackOpen else { return false }
        let field = window.firstResponder as? PlaceholderTextView
        if window.firstResponder is NSTextView && field == nil { return false }
        func chat() -> PlaceholderTextView? { Self.field("q\(call.tab).chat", in: window.contentView) }
        if e.keyCode == 123 || e.keyCode == 124 {
            if window.firstResponder is NSTextView { return false }
            let t = min(max(call.tab + (e.keyCode == 124 ? 1 : -1), 0), call.single ? 0 : call.q.count)
            if t != call.tab { animate { call.tab = t } }
            return true
        }
        guard call.tab < call.q.count else { return false }
        switch e.keyCode {
        case 48:
            if let f = field {
                if f.key.hasSuffix(".chat") { window.makeFirstResponder(window.contentView); return true }
                if f.key.hasPrefix("q"), let c = chat() { window.makeFirstResponder(c); return true }
                return false
            }
            guard let c = chat() else { return false }
            window.makeFirstResponder(c)
            return true
        case 45:
            if field != nil { return false }
            call.noteOpen.insert(call.tab)
            focusField("q\(call.tab).note")
            return true
        case 126, 125, 49:
            if let f = field {
                guard f.key.hasSuffix(".note"), e.keyCode == 126, f.caretOnFirstLine else { return false }
                window.makeFirstResponder(window.contentView)
                return call.keyHandlers[call.tab]?("last") ?? false
            }
            let k = e.keyCode == 126 ? "up" : e.keyCode == 125 ? "down" : "space"
            if call.keyHandlers[call.tab]?(k) == true { return true }
            if k == "down" {
                if let n = Self.field("q\(call.tab).note", in: window.contentView) { window.makeFirstResponder(n); return true }
                if call.live {
                    call.noteOpen.insert(call.tab)
                    let tab = call.tab
                    DispatchQueue.main.async { [window] in if let w = window, let n = Self.field("q\(tab).note", in: w.contentView) { w.makeFirstResponder(n) } }
                    return true
                }
            }
            return false
        default: return false
        }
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
            NSSound(named: "Glass")?.play()
            NSApp.setActivationPolicy(.regular)
            self?.window.orderFrontRegardless()
        }
        store.onNag = { [weak self] in
            NSSound(named: "Glass")?.play()
            NSApp.setActivationPolicy(.regular)
            if NSApp.isActive == false { NSApp.requestUserAttention(.criticalRequest) }
            self?.window.orderFrontRegardless()
        }
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.updateBlink() }
        }
        store.onEmpty = { [weak self] in self?.window.orderOut(nil); NSApp.setActivationPolicy(.accessory) }
        LayoutState.shared.$zoomed.sink { [weak self] z in self?.window.title = z ? "Huddle · chat zoomed" : "Huddle" }.store(in: &bag)
        refreshStatus()
        if !CommandLine.arguments.contains("--quiet") { DispatchQueue.main.async { [weak self] in self?.openWindow() } }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in (self?.mainlineKey(e) ?? false) ? nil : e }
        installEditMenu()
        pruneCalls()
    }

    /// An accessory app has no main menu, and without an Edit menu macOS never delivers ⌘C, ⌘V or ⌘Z to text fields.
    func installEditMenu() {
        let main = NSMenu()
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

    func windowShouldClose(_ sender: NSWindow) -> Bool { sender.orderOut(nil); NSApp.setActivationPolicy(.accessory); return false }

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
        status.button?.image = statusImage(store.waiting, inverted: blinkOn)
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
        menu.addItem(.separator())
        let open = NSMenuItem(title: "Open Huddle", action: #selector(openWindow), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        let quit = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.attributedTitle = rowTitle("Quit", "")
        menu.addItem(quit)
        menu.delegate = self
        status.menu = menu
    }

    func callTime(_ c: CallModel) -> String {
        switch c.state {
        case .expired: return "Expired"
        case .cancelled: return "Cancelled"
        default:
            let left = store.remaining(c)
            return (left < 300 ? "▲ " : "") + clock(left)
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

    @objc func openWindow() {
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

@main enum HuddleMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
