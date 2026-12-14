import SwiftUI

func dynamicColor(light: NSColor, dark: NSColor) -> NSColor {
    NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
}

enum T {
    static let accentNS = dynamicColor(light: NSColor(srgbRed: 0.04, green: 0.42, blue: 1, alpha: 1), dark: NSColor(srgbRed: 0.30, green: 0.58, blue: 1, alpha: 1))
    static let pageNS = dynamicColor(light: .white, dark: NSColor(srgbRed: 0.08, green: 0.09, blue: 0.12, alpha: 1))
    static let accent = Color(nsColor: accentNS)
    static let page = Color(nsColor: pageNS)
    static let border = accent.opacity(0.25)
    static let faint = accent.opacity(0.07)
    static let done = Color(nsColor: dynamicColor(light: NSColor(srgbRed: 0.10, green: 0.62, blue: 0.30, alpha: 1), dark: NSColor(srgbRed: 0.30, green: 0.80, blue: 0.48, alpha: 1)))
    static let note = Color(nsColor: dynamicColor(light: NSColor(srgbRed: 0.90, green: 0.50, blue: 0.05, alpha: 1), dark: NSColor(srgbRed: 1, green: 0.66, blue: 0.25, alpha: 1)))
    static let muted = Color.secondary
    static let ink = accent
    static let inkText = Color.white
}

struct Chip: View {
    let text: String
    var body: some View {
        Text(text).font(.caption)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(T.border))
    }
}

struct PrimaryButton: View {
    let title: String
    var icon: String? = nil
    var enabled = true
    var shortcut: KeyboardShortcut? = nil
    let action: () -> Void
    @StateObject private var hover = Flag()
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) { if let i = icon { Image(systemName: i) }; Text(title) }.fontWeight(.semibold)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .foregroundColor(T.inkText)
                .background(RoundedRectangle(cornerRadius: 8).fill(T.ink.opacity(enabled ? (hover.on ? 0.82 : 1) : 0.35)))
        }.buttonStyle(.plain).disabled(!enabled).keyboardShortcut(shortcut).pointer(active: enabled)
        .onHover { h in withAnimation(Motion.quick) { hover.on = h } }
    }
}

struct OutlineButton: View {
    let title: String
    var icon: String? = nil
    var shortcut: KeyboardShortcut? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) { if let i = icon { Image(systemName: i) }; Text(title) }.padding(.horizontal, 12).padding(.vertical, 7)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(T.border))
                .hoverTint()
        }.buttonStyle(.plain).keyboardShortcut(shortcut).pointer()
    }
}

struct LinkButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { Text(title).underline().font(.callout) }.buttonStyle(.plain).pointer()
    }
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
        (placeholder as NSString).draw(with: rect, options: [.usesLineFragmentOrigin], attributes: [.font: font ?? NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.placeholderTextColor])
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
        tv.font = NSFont.preferredFont(forTextStyle: .body)
        tv.textColor = .labelColor
        tv.insertionPointColor = .labelColor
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
        if tv.string != text { tv.string = text }
        tv.placeholder = placeholder
        tv.onPasteImage = onPasteImage
        tv.onPasteLongText = onPasteLongText
        tv.needsDisplay = true
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView sv: NSScrollView, context: Context) -> CGSize? {
        guard let tv = sv.documentView as? NSTextView, let lm = tv.layoutManager, let tc = tv.textContainer else { return nil }
        let w = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? (sv.bounds.width > 0 ? sv.bounds.width : 300)
        tc.containerSize = NSSize(width: max(1, w - 2 * Self.inset.width), height: .greatestFiniteMagnitude)
        lm.ensureLayout(for: tc)
        let used = lm.usedRect(for: tc).height + 2 * Self.inset.height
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

/// Boxed text area: the field plus its border, the look every text box in the app shares.
struct BoxedTextArea: View {
    @Binding var text: String
    var placeholder = ""
    var minHeight: CGFloat = 60
    var submitOnEnter = false
    var onSubmit: (() -> Void)? = nil
    var autofocus = false
    var body: some View {
        TextArea(text: $text, placeholder: placeholder, minHeight: minHeight, submitOnEnter: submitOnEnter, onSubmit: onSubmit, autofocus: autofocus)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(T.border))
    }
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
                                    .frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 8))
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(T.border))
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
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(T.border))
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
