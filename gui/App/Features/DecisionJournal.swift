import SwiftUI

/// Everything you have decided, searchable, with how you tend to decide, and an export for the repo.
struct DecisionJournal: LabFeature {
    let title = "Decision log"
    let blurb = "Keeps what you were asked and what you answered, across all sessions. Search it, see how often you go with the agent's pick, and copy decisions as Markdown for a pull request or a design note. Stays on your Mac."
    let group = LabGroup.memory
    let usesDecisions = true

    func view(_ slot: LabSlot) -> AnyView? {
        switch slot {
        case .inbox: return AnyView(JournalButton())
        default: return nil
        }
    }

    static var window: NSWindow?
    static func open() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 640), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.title = "Decision log"
            w.backgroundColor = T.pageNS
            w.isReleasedWhenClosed = false
            w.contentView = FirstMouseHostingView(rootView: JournalView())
            w.center()
            window = w
        }
        Decisions.shared.load()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct JournalButton: View {
    @ObservedObject var log = Decisions.shared
    var body: some View {
        LabButton(title: log.all.isEmpty ? "Decision log" : "Decision log · \(log.all.count)", icon: "book.closed") { DecisionJournal.open() }
            .padding(.horizontal, 12).padding(.bottom, 8).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct JournalStats: Equatable {
    var answered = 0, seconds = 0.0
    var agreed = 0, withTag = 0

    init(_ d: [Decision]) {
        let a = d.filter { $0.kind == "answer" }
        answered = a.count
        let s = a.map(\.seconds).sorted()
        seconds = s.isEmpty ? 0 : s[s.count / 2]
        let tagged = a.filter { $0.recommended != nil }
        withTag = tagged.count
        agreed = tagged.filter { $0.picked.contains($0.recommended!) }.count
    }

    static func span(_ s: Double) -> String { s < 90 ? "\(Int(s)) s" : s < 5400 ? "\(Int(s / 60)) min" : String(format: "%.1f h", s / 3600) }
}

func journalMarkdown(_ d: [Decision]) -> String {
    d.map { x in
        var s = "### \(x.question.split(separator: "\n").first.map(String.init) ?? x.header)\n\n"
        s += x.kind == "answer" ? "**Decided:** \(x.answer)\n" : x.kind == "reframe" ? "**Sent back:** \(x.answer)\n" : "**Dismissed**\n"
        if !x.note.isEmpty { s += "\n\(x.note)\n" }
        let other = x.options.enumerated().filter { !x.picked.contains($0.offset) }.map { $0.element }
        if !other.isEmpty { s += "\nNot chosen: \(other.joined(separator: "; "))\n" }
        return s + "\n_\(x.date.formatted(date: .abbreviated, time: .omitted)) · \(x.repo)\(x.branch.isEmpty ? "" : " · " + x.branch)_\n"
    }.joined(separator: "\n")
}

final class JournalState: ObservableObject {
    @Published var query = ""
    @Published var repo = ""
    @Published var copied = false

    func shown(_ all: [Decision]) -> [Decision] {
        let words = query.lowercased().split(separator: " ")
        return all.reversed().filter { d in
            (repo.isEmpty || d.repo == repo) && words.allSatisfy { w in "\(d.question) \(d.answer) \(d.note) \(d.repo) \(d.branch) \(d.title)".lowercased().contains(w) }
        }
    }
}

struct JournalView: View {
    @ObservedObject var log = Decisions.shared
    @StateObject private var st = JournalState()
    var body: some View {
        let list = st.shown(log.all), s = JournalStats(list)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                TextField("Search questions, answers and notes", text: $st.query).textFieldStyle(.roundedBorder)
                Picker("", selection: $st.repo) {
                    Text("All repos").tag("")
                    ForEach(Array(Set(log.all.map(\.repo))).sorted(), id: \.self) { Text($0).tag($0) }
                }.labelsHidden().frame(width: 170)
                LabButton(title: st.copied ? "Copied" : "Copy as Markdown", icon: st.copied ? "checkmark" : "doc.on.doc") {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(journalMarkdown(list), forType: .string)
                    st.copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { st.copied = false }
                }.disabled(list.isEmpty)
            }.padding(16)
            HStack(spacing: 28) {
                stat("\(s.answered)", "answered")
                stat(s.answered == 0 ? "–" : JournalStats.span(s.seconds), "typical time to answer")
                stat(s.withTag == 0 ? "–" : "\(Int((Double(s.agreed) / Double(s.withTag) * 100).rounded()))%", "went with the agent's pick")
                Spacer()
            }.padding(.horizontal, 16).padding(.bottom, 14)
            Divider()
            if list.isEmpty {
                Text(log.all.isEmpty ? "Answers you send while this lab is on show up here." : "Nothing matches.").foregroundColor(T.muted).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView { LazyVStack(alignment: .leading, spacing: 0) { ForEach(list) { d in row(d); Divider() } } }
            }
        }.frame(minWidth: 640, minHeight: 420).background(T.page)
    }

    func stat(_ n: String, _ what: String) -> some View {
        VStack(alignment: .leading, spacing: 2) { Text(n).font(.title2.weight(.semibold).monospacedDigit()); Text(what).font(.caption).foregroundColor(T.muted) }
    }

    func row(_ d: Decision) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: d.kind == "answer" ? "checkmark.circle.fill" : d.kind == "reframe" ? "arrow.uturn.left" : "xmark").foregroundColor(d.kind == "answer" ? T.done : T.muted).frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(d.question.split(separator: "\n").first.map(String.init) ?? d.header).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                Text(d.kind == "dismiss" ? "Dismissed" : d.kind == "reframe" ? "Sent back: \(d.answer)" : d.answer).fixedSize(horizontal: false, vertical: true)
                if !d.note.isEmpty { Text(d.note).font(.callout).foregroundColor(T.muted).lineLimit(4) }
                Text("\(d.date.formatted(date: .abbreviated, time: .shortened)) · \(d.repo)\(d.branch.isEmpty ? "" : " · " + d.branch)").font(.caption).foregroundColor(T.muted)
            }.textSelection(.enabled)
            Spacer(minLength: 8)
            Button { animate { log.remove(d.id) } } label: { Image(systemName: "trash").font(.callout).foregroundColor(T.muted) }.buttonStyle(.plain).pointer().help("Forget this one").accessibilityLabel("Forget this decision")
        }.padding(.horizontal, 16).padding(.vertical, 12)
    }
}
