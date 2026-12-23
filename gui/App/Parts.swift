import SwiftUI

/// The small parts every screen is made of. See docs/design/README.md for when to use which.

/// A short coloured word: Recommended, Skipped, Picked.
struct Tag: View {
    let text: String
    var tint = Tint.gray
    var icon: String? = nil
    var body: some View {
        HStack(spacing: 4) { if let i = icon { Image(systemName: i).font(.system(size: 9, weight: .bold)) }; Text(text) }
            .font(.system(size: 11, weight: .medium)).lineLimit(1)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .foregroundColor(tint.fg).background(RoundedRectangle(cornerRadius: 4).fill(tint.bg))
    }
}

/// The one solid button of a screen: Next, Send.
struct PrimaryButton: View {
    let title: String
    var icon: String? = nil
    var enabled = true
    var shortcut: KeyboardShortcut? = nil
    /// The taller one beside the note.
    var large = false
    let action: () -> Void
    @StateObject private var hover = Flag()
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) { if let i = icon { Image(systemName: i) }; Text(title).lineLimit(1) }
                .font(.system(size: large ? 14 : 13, weight: .medium))
                .padding(.horizontal, large ? 20 : 12).frame(height: large ? 38 : 32)
                .foregroundColor(T.onAccent)
                .background(RoundedRectangle(cornerRadius: large ? 8 : 6).fill(T.accent.opacity(enabled ? (hover.on ? 0.88 : 1) : 0.75)))
        }.buttonStyle(.plain).disabled(!enabled).keyboardShortcut(shortcut).pointer(active: enabled)
        .onHover { h in withAnimation(Motion.quick) { hover.on = h } }
    }
}

/// A grey button, for the main thing to do inside a peek or a dialog: Pick 3, Use this.
struct OutlineButton: View {
    let title: String
    var icon: String? = nil
    var shortcut: KeyboardShortcut? = nil
    let action: () -> Void
    @StateObject private var hover = Flag()
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) { if let i = icon { Image(systemName: i) }; Text(title).lineLimit(1) }
                .font(.system(size: 13, weight: .medium)).foregroundColor(T.ink)
                .padding(.horizontal, 12).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 6).fill(hover.on ? T.fillStrong : T.fill))
        }.buttonStyle(.plain).keyboardShortcut(shortcut).pointer()
        .onHover { h in withAnimation(Motion.quick) { hover.on = h } }
    }
}

/// A quiet button with no fill until hovered: Snooze, Dismiss, Cancel.
struct TextButton: View {
    let title: String
    var icon: String? = nil
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) { if let i = icon { Image(systemName: i) }; Text(title).lineLimit(1) }
                .font(.system(size: 13, weight: .medium)).foregroundColor(T.muted)
                .padding(.horizontal, 6).frame(height: 28).contentShape(Rectangle()).hoverTint(6)
        }.buttonStyle(.plain).pointer()
    }
}

/// Blue words, no underline: Plain words, Clear answer, Undo.
struct LinkButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) { Text(title).font(.system(size: 12, weight: .medium)).foregroundColor(T.link).multilineTextAlignment(.leading).contentShape(Rectangle()) }
            .buttonStyle(.plain).pointer()
    }
}

/// A small icon and word in grey: the row above the note, and the row under a reply.
struct ToolButton: View {
    let title: String
    let icon: String
    var active = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) { Image(systemName: icon); Text(title).lineLimit(1) }
                .font(.system(size: 12, weight: .medium)).foregroundColor(active ? T.ink : T.muted)
                .padding(.horizontal, 8).frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(active ? T.fill : Color.clear))
                .contentShape(Rectangle()).hoverTint(6)
        }.buttonStyle(.plain).pointer().fixedSize()
    }
}

struct IconButton: View {
    let icon: String
    let help: String
    var size: CGFloat = 13
    var tint = T.muted
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size, weight: .medium)).foregroundColor(tint)
                .frame(width: 26, height: 26).contentShape(Rectangle()).hoverTint(6)
        }.buttonStyle(.plain).pointer().help(help).accessibilityLabel(help)
    }
}

/// A coloured strip that says one thing: yellow for good to know, orange for a conflict, grey for closed.
struct Callout<C: View>: View {
    let tint: Tint
    let icon: String
    /// One underlined thing to do about it.
    var actionTitle: String? = nil
    var action: () -> Void = {}
    var onClose: (() -> Void)? = nil
    @ViewBuilder var content: C
    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium)).frame(width: 16, height: 19)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) { content.fixedSize(horizontal: true, vertical: false); Spacer(minLength: 0); link }
                VStack(alignment: .leading, spacing: 4) { content.fixedSize(horizontal: false, vertical: true); link }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if let c = onClose {
                Button(action: c) { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)).frame(width: 16, height: 19).contentShape(Rectangle()) }
                    .buttonStyle(.plain).pointer().help("Dismiss").accessibilityLabel("Dismiss")
            }
        }
        .type(.small).foregroundColor(tint.fg)
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(tint.bg))
    }

    @ViewBuilder var link: some View {
        if let a = actionTitle {
            Button(action: action) { Text(a).font(.system(size: 12, weight: .semibold)).underline().multilineTextAlignment(.leading) }.buttonStyle(.plain).pointer()
        }
    }
}

/// A triangle and a word that opens what is under it.
struct Disclosure: View {
    let title: String
    let open: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).rotationEffect(.degrees(open ? 90 : 0)).frame(width: 12)
                Text(title)
            }.font(.system(size: 12, weight: .medium)).foregroundColor(T.muted).contentShape(Rectangle())
        }.buttonStyle(.plain).pointer().accessibilityValue(open ? "open" : "closed")
    }
}

private struct AnyInsettableShape: InsettableShape {
    private let draw: @Sendable (CGRect) -> Path
    private var by: CGFloat = 0
    init<S: InsettableShape>(_ s: S) { draw = { s.path(in: $0) } }
    func path(in r: CGRect) -> Path { draw(r.insetBy(dx: by, dy: by)) }
    func inset(by d: CGFloat) -> AnyInsettableShape { var c = self; c.by += d; return c }
}

/// The round or square mark of an option: a grey outline, or solid blue with a tick.
struct Marker: View {
    let on: Bool
    let multi: Bool
    var body: some View {
        let shape = multi ? AnyInsettableShape(RoundedRectangle(cornerRadius: 5)) : AnyInsettableShape(Circle())
        ZStack {
            if on {
                shape.fill(T.accent)
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundColor(T.onAccent)
            } else { shape.strokeBorder(T.knob, lineWidth: 1.5) }
        }.frame(width: 18, height: 18)
    }
}

/// Two or three words, one lit: Ignore, Some, A lot.
struct Segments<V: Hashable>: View {
    let values: [V]
    let title: (V) -> String
    @Binding var selection: V
    var body: some View {
        HStack(spacing: 2) {
            ForEach(values, id: \.self) { v in
                let on = v == selection
                Button { selection = v } label: {
                    Text(title(v)).font(.system(size: 12, weight: .medium)).lineLimit(1).foregroundColor(on ? Tint.blue.fg : T.muted)
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(on ? Tint.blue.bg : Color.clear)).contentShape(Rectangle())
                }.buttonStyle(.plain).pointer().accessibilityAddTraits(on ? .isSelected : [])
            }
        }.fixedSize()
    }
}

struct SmallSwitch: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View {
        Button { withAnimation(Motion.quick) { c.isOn.toggle() } } label: {
            Capsule().fill(c.isOn ? T.accent : T.knob).frame(width: 30, height: 18)
                .overlay(alignment: c.isOn ? .trailing : .leading) { Circle().fill(Color.white).frame(width: 14, height: 14).padding(2) }
                .contentShape(Rectangle())
        }.buttonStyle(.plain).pointer().accessibilityValue(c.isOn ? "on" : "off")
    }
}

/// The dark strip at the bottom that says what just happened.
struct Toast: View {
    let text: String
    var icon: String? = nil
    var body: some View {
        HStack(spacing: 8) { if let i = icon { Image(systemName: i) }; Text(text) }
            .font(.system(size: 13, weight: .medium)).foregroundColor(T.onToast)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 8).fill(T.toast))
    }
}

/// The word in a grey tag; for places that have no colour of their own.
struct Chip: View {
    let text: String
    var body: some View { Tag(text: text) }
}

/// The line between table rows; the only line in the design.
struct Hairline: View {
    var body: some View { Rectangle().fill(T.line).frame(height: 1) }
}
