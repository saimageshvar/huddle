import SwiftUI

func dynamicColor(light: NSColor, dark: NSColor) -> NSColor {
    NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
}

private func hex(_ v: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
}
private func pair(_ light: UInt32, _ dark: UInt32) -> NSColor { dynamicColor(light: hex(light), dark: hex(dark)) }
private func color(_ light: UInt32, _ dark: UInt32) -> Color { Color(nsColor: pair(light, dark)) }

/// The colours of docs/design/README.md. One meaning each.
enum T {
    static let accentNS = pair(0x1f6fc4, 0x2a76c9)
    static let pageNS = pair(0xffffff, 0x191919)
    static let inkNS = pair(0x2c2c2b, 0xf0efed)
    static let mutedNS = pair(0x65635f, 0xa8a5a0)
    static let page = Color(nsColor: pageNS)
    /// The agent strip, the assistant and side peeks.
    static let side = color(0xf9f8f7, 0x202020)
    static let ink = Color(nsColor: inkNS)
    static let muted = Color(nsColor: mutedNS)
    /// Tables only.
    static let line = color(0xe9e8e5, 0x2f2f2d)
    /// Fields and the open tab.
    static let fill = color(0xf0efed, 0x2a2a29)
    /// Under a pressed or hovered thing that already sits on `fill` or `side`.
    static let fillStrong = color(0xe5e3e0, 0x383836)
    /// Next, Send, ticked marks and the user's own messages.
    static let accent = Color(nsColor: accentNS)
    static let onAccent = Color.white
    static let link = color(0x1a62b0, 0x7db4ef)
    static let pick = color(0xe5f2fc, 0x233850)
    static let knob = color(0x8c8984, 0x7f7c77)
    /// The assistant's messages.
    static let bubble = color(0xffffff, 0x2f2f2e)
    /// Menus, centre peeks and the message box: whatever floats.
    static let pop = color(0xffffff, 0x252525)
    static let done = color(0x2f7d54, 0x6cc293)
    static let warn = color(0xa8720b, 0xe0ac45)
    static let ai = color(0x8250b4, 0xc39be8)
    static let toast = color(0x2c2c2b, 0xf0efed)
    static let onToast = color(0xffffff, 0x191919)
    static let dim = Color(nsColor: dynamicColor(light: NSColor(srgbRed: 0.08, green: 0.08, blue: 0.07, alpha: 0.34), dark: NSColor(white: 0, alpha: 0.55)))
}

/// A pale fill and the text colour that reads on it.
struct Tint {
    let bg: Color
    let fg: Color
    static let blue = Tint(bg: color(0xe5f2fc, 0x2b4866), fg: color(0x1d5488, 0xb5d6f7))
    static let green = Tint(bg: color(0xe8f1ec, 0x263d30), fg: color(0x24613f, 0xa3d6b8))
    static let yellow = Tint(bg: color(0xf9f3dc, 0x443a1f), fg: color(0x6b4a08, 0xf0d48c))
    static let orange = Tint(bg: color(0xfbebde, 0x53361f), fg: color(0x85460f, 0xf3c199))
    static let red = Tint(bg: color(0xfce9e7, 0x502c29), fg: color(0x9a2f27, 0xf2b4ae))
    static let purple = Tint(bg: color(0xf3ebf9, 0x3c2d47), fg: color(0x69408a, 0xd9bdf0))
    static let pink = Tint(bg: color(0xfae9f1, 0x4e2b3c), fg: color(0x8f2f62, 0xf0b3d0))
    static let gray = Tint(bg: color(0xf0efed, 0x383836), fg: color(0x55534e, 0xcfccc6))
}

/// Size and line height together, as size/line in the design.
enum TextKind {
    case page, peek, narrow, option, body, small, meta, tiny
    /// 22/29, 18/24, 16/22, 14/21, 14/21, 13/19, 12/18, 11/16.
    var size: CGFloat { switch self { case .page: 22; case .peek: 18; case .narrow: 16; case .option, .body: 14; case .small: 13; case .meta: 12; case .tiny: 11 } }
    var weight: Font.Weight { switch self { case .page, .peek, .narrow: .bold; case .option: .semibold; default: .regular } }
    var leading: CGFloat { switch self { case .page: 3; case .peek, .narrow: 2.5; case .option, .body: 4; case .small: 3; default: 2.5 } }
    var font: Font { .system(size: size, weight: weight) }
}

extension View {
    func type(_ k: TextKind) -> some View { font(k.font).lineSpacing(k.leading) }
    /// The shadow of a thing that floats: menus and centre peeks.
    func floating() -> some View { shadow(color: .black.opacity(0.18), radius: 15, y: 8) }
}

/// NSTextView draws the placeholder at the same inset as the text and cursor, so they cannot drift apart.
struct Attachment: Identifiable {
    let id = UUID()
    let path: String
    let image: NSImage
}

final class PlaceholderTextView: NSTextView {
    var placeholder = ""
    var key = ""
    var onPasteImage: ((Data) -> Void)?
    var onPasteLongText: ((String) -> Void)?

    /// An image on the pasteboard becomes an attachment; anything with text in it pastes as text.
    override func paste(_ sender: Any?) {
        let pb = NSPasteboard.general
        let text = pb.string(forType: .string)
        if onPasteImage != nil, text == nil || !text!.contains("\n"), let data = Self.pngData(pb) {
            onPasteImage?(data)
            return
        }
        if let cb = onPasteLongText, let t = pb.string(forType: .string), t.count >= 600 || t.split(separator: "\n").count >= 8 {
            cb(t)
            return
        }
        super.paste(sender)
    }

    /// Without these, a plain-text view disables Paste (and cmd-V) for an image-only pasteboard, so paste() never runs.
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        onPasteImage == nil ? super.readablePasteboardTypes : super.readablePasteboardTypes + [.png, .tiff, .fileURL]
    }

    /// True when the caret sits on the first visual line, so Up should leave the box instead of moving the caret.
    var caretOnFirstLine: Bool {
        guard let lm = layoutManager, string.count > 0 else { return true }
        let i = min(selectedRange().location, max(string.count - 1, 0))
        return lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: i), effectiveRange: nil).minY <= 1
    }

    static func pngData(_ pb: NSPasteboard) -> Data? {
        func png(_ d: Data) -> Data? { NSBitmapImageRep(data: d)?.representation(using: .png, properties: [:]) }
        if let d = pb.data(forType: .png) { return d }
        if let d = pb.data(forType: .tiff) { return png(d) }
        let opts: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: ["public.image"]]
        if let u = (pb.readObjects(forClasses: [NSURL.self], options: opts) as? [URL])?.first, let d = try? Data(contentsOf: u) { return png(d) }
        return nil
    }
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty else { return }
        let x = textContainerInset.width + (textContainer?.lineFragmentPadding ?? 0)
        let rect = NSRect(x: x, y: textContainerInset.height, width: max(1, bounds.width - x - textContainerInset.width), height: bounds.height)
        (placeholder as NSString).draw(with: rect, options: [.usesLineFragmentOrigin], attributes: [.font: font ?? NSFont.systemFont(ofSize: 14), .foregroundColor: T.mutedNS])
    }
    override func didChangeText() { super.didChangeText(); needsDisplay = true }
}

struct TextArea: NSViewRepresentable {
    @Binding var text: String
    var placeholder = ""
    var minHeight: CGFloat = 60
    var maxHeight: CGFloat = 180
    var submitOnEnter = false
    var onSubmit: (() -> Void)? = nil
    var onPasteImage: ((Data) -> Void)? = nil
    var onPasteLongText: ((String) -> Void)? = nil
    var key = ""
    var autofocus = false
    static let inset = NSSize(width: 10, height: 9)

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let tv = PlaceholderTextView()
        tv.delegate = context.coordinator
        tv.isRichText = false
        tv.allowsUndo = true
        tv.drawsBackground = false
        tv.font = NSFont.systemFont(ofSize: 14)
        tv.textColor = T.inkNS
        tv.insertionPointColor = T.accentNS
        tv.textContainerInset = Self.inset
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.isVerticallyResizable = true
        tv.autoresizingMask = [.width]
        tv.placeholder = placeholder
        tv.key = key
        tv.onPasteImage = onPasteImage
        tv.onPasteLongText = onPasteLongText
        tv.string = text
        if autofocus { DispatchQueue.main.async { [weak tv] in tv?.window?.makeFirstResponder(tv) } }
        let sv = NSScrollView()
        sv.drawsBackground = false
        sv.hasVerticalScroller = false
        sv.borderType = .noBorder
        sv.documentView = tv
        return sv
    }

    func updateNSView(_ sv: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = sv.documentView as? PlaceholderTextView else { return }
        if tv.string != text { tv.string = text; sv.invalidateIntrinsicContentSize() }
        tv.placeholder = placeholder
        tv.onPasteImage = onPasteImage
        tv.onPasteLongText = onPasteLongText
        tv.needsDisplay = true
    }

    private static let ruler: (NSTextStorage, NSLayoutManager, NSTextContainer) = {
        let s = NSTextStorage(), lm = NSLayoutManager(), tc = NSTextContainer()
        tc.lineFragmentPadding = 0
        lm.addTextContainer(tc); s.addLayoutManager(lm)
        return (s, lm, tc)
    }()

    /// Measured apart from the view on screen, which may still hold the text from before a change.
    static func height(of text: String, width: CGFloat) -> CGFloat {
        let (s, lm, tc) = ruler
        tc.containerSize = NSSize(width: max(1, width - 2 * inset.width), height: .greatestFiniteMagnitude)
        s.setAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 14)]))
        lm.ensureLayout(for: tc)
        return lm.usedRect(for: tc).height + 2 * inset.height
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView sv: NSScrollView, context: Context) -> CGSize? {
        let w = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? (sv.bounds.width > 0 ? sv.bounds.width : 300)
        let used = Self.height(of: text, width: w)
        sv.hasVerticalScroller = used > maxHeight
        return CGSize(width: w, height: min(max(used, minHeight), maxHeight))
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TextArea
        init(_ p: TextArea) { parent = p }
        func textDidChange(_ n: Notification) {
            guard let tv = n.object as? NSTextView else { return }
            parent.text = tv.string
        }
        func textView(_ tv: NSTextView, doCommandBy sel: Selector) -> Bool {
            guard sel == #selector(NSResponder.insertNewline(_:)), parent.submitOnEnter,
                  !(NSApp.currentEvent?.modifierFlags.contains(.shift) ?? false) else { return false }
            parent.onSubmit?()
            return true
        }
    }
}

/// A text area on the pale fill every field shares.
struct BoxedTextArea: View {
    @Binding var text: String
    var placeholder = ""
    var minHeight: CGFloat = 60
    var submitOnEnter = false
    var onSubmit: (() -> Void)? = nil
    var autofocus = false
    var body: some View {
        TextArea(text: $text, placeholder: placeholder, minHeight: minHeight, submitOnEnter: submitOnEnter, onSubmit: onSubmit, autofocus: autofocus)
            .background(RoundedRectangle(cornerRadius: 8).fill(T.fill))
    }
}

/// How a text field sits on what is behind it.
enum FieldLook {
    /// Pale fill, on the page.
    case filled
    /// White with a blue edge: the own-answer field, the only field that sits on a filled row.
    case ringed
    /// Nothing of its own; the parent draws the surface.
    case bare
}

/// The text box every answer, note and chat message uses: thumbnails of pasted images on top, text below.
struct AttachArea: View {
    @ObservedObject var call: CallModel
    let key: String
    @Binding var text: String
    var placeholder = ""
    var minHeight: CGFloat = 60
    var maxHeight: CGFloat = 160
    var submitOnEnter = false
    var onSubmit: (() -> Void)? = nil
    var look = FieldLook.filled

    var body: some View {
        let imgs = call.attachments[key] ?? []
        let pastes = call.pastes[key] ?? []
        VStack(alignment: .leading, spacing: 0) {
            if !imgs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(imgs) { a in
                            ZStack(alignment: .topTrailing) {
                                Image(nsImage: a.image).resizable().scaledToFill()
                                    .frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 6))
                                    .onTapGesture { call.bigImage = a.path }.pointer()
                                Button { call.removeImage(key, a.id) } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundColor(T.ink)
                                        .background(Circle().fill(T.page))
                                }.buttonStyle(.plain).offset(x: 6, y: -6)
                            }
                        }
                    }.padding(.horizontal, 10).padding(.top, 12).padding(.bottom, 2)
                }
            }
            if !pastes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(pastes) { p in PasteChip(paste: p, onRemove: { call.pastes[key]?.removeAll { $0.id == p.id } }) }
                }.padding(.horizontal, 10).padding(.top, 10)
            }
            TextArea(text: $text, placeholder: placeholder, minHeight: minHeight, maxHeight: maxHeight, submitOnEnter: submitOnEnter, onSubmit: onSubmit,
                     onPasteImage: { call.addImage($0, key) },
                     onPasteLongText: key.hasSuffix(".chat") ? { call.pastes[key, default: []].append(PastedText(text: $0)) } : nil,
                     key: key)
        }
        .background(RoundedRectangle(cornerRadius: look == .ringed ? 6 : 8).fill(look == .filled ? T.fill : look == .ringed ? T.page : Color.clear))
        .overlay { if look == .ringed { RoundedRectangle(cornerRadius: 6).strokeBorder(T.accent, lineWidth: 2) } }
    }
}

/// Short UI motion that turns off with Reduce Motion; the divider drag never goes through it.
enum Motion {
    static var gentle: Animation? { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .smooth(duration: 0.26) }
    static var quick: Animation? { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .snappy(duration: 0.18) }
}

func animate(_ change: () -> Void) { withAnimation(Motion.quick, change) }

/// A chat row fades and rises once when it first appears; a row older than half a second (a recycled or rebuilt one) shows at once. Render-only, so streaming height and scrolling are untouched.
struct Arrive: ViewModifier {
    @StateObject private var shown: Flag
    init(born: Date) { _shown = StateObject(wrappedValue: Flag(Motion.gentle == nil || Date().timeIntervalSince(born) > 0.5)) }
    func body(content: Content) -> some View {
        content.opacity(shown.on ? 1 : 0).offset(y: shown.on ? 0 : 8)
            .onAppear { if !shown.on { withAnimation(Motion.gentle) { shown.on = true } } }
    }
}

/// Hover tint for anything clickable; a StateObject so a parent redraw does not reset it.
struct HoverTint: ViewModifier {
    var radius: CGFloat = 8
    @StateObject private var hover = Flag()
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: radius).fill(T.ink.opacity(hover.on ? 0.09 : 0)))
            .onHover { h in withAnimation(Motion.quick) { hover.on = h } }
    }
}

final class Inside: ObservableObject { var on = false }

/// Hand cursor over anything clickable; push/pop is balanced even when the view disappears under the pointer.
struct PointerCursor: ViewModifier {
    var cursor: NSCursor
    var active: Bool
    @StateObject private var inside = Inside()
    func body(content: Content) -> some View {
        content
            .onHover { h in
                guard active, h != inside.on else { return }
                inside.on = h
                if h { cursor.push() } else { NSCursor.pop() }
            }
            .onDisappear { if inside.on { inside.on = false; NSCursor.pop() } }
    }
}

extension View {
    func hoverTint(_ radius: CGFloat = 8) -> some View { modifier(HoverTint(radius: radius)) }
    func pointer(_ cursor: NSCursor = .pointingHand, active: Bool = true) -> some View { modifier(PointerCursor(cursor: cursor, active: active)) }
}
