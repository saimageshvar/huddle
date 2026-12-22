import SwiftUI

/// Counts where the names in a question are used, so "rename it" comes with a size.
struct BlastRadius: LabFeature {
    let title = "Where is it used?"
    let blurb = "Finds the functions, files and settings a question names and shows how many places use each, with links to them. Searches with git on your Mac; no model call."
    let group = LabGroup.understand

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .tools(let c, let i) = slot, !Usage.names(c.request.questions[i]).isEmpty else { return nil }
        return AnyView(UsageButton(call: c, st: c.lab(Usage.self), i: i))
    }
}

struct UsedName: Identifiable { let name: String; var hits = 0; var files: [(path: String, count: Int)] = []; var isFile = false; var failed = false; var id: String { name } }

final class Usage: LabState {
    @Published var found: [Int: [UsedName]] = [:]
    @Published var error: String?
    var root = ""

    private static let pattern = try! NSRegularExpression(pattern: #"`([^`\n]{2,60})`|\b([a-z][a-z0-9]*(?:_[a-z0-9]+)+|[a-z]+(?:[A-Z][a-z0-9]+)+|(?:[A-Z][a-z0-9]+){2,}|(?:[\w-]+/)+[\w-]+\.\w{1,5})\b"#)

    static func names(_ q: Question) -> [String] {
        let s = ([q.question] + q.options.flatMap { [$0.label, $0.description ?? ""] }).joined(separator: "\n")
        var out: [String] = []
        for m in pattern.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            guard let r = Range(m.range(at: 1), in: s) ?? Range(m.range(at: 2), in: s) else { continue }
            let n = String(s[r]).trimmingCharacters(in: CharacterSet(charactersIn: "() "))
            if n.count > 2, !n.contains(" "), !out.contains(n) { out.append(n) }
        }
        return Array(out.prefix(8))
    }

    func load(_ c: CallModel, _ i: Int) {
        guard found[i] == nil else { return }
        let names = Self.names(c.request.questions[i]), cwd = c.request.cwd
        DispatchQueue.global(qos: .userInitiated).async {
            let top = runLocalNow("/usr/bin/git", ["rev-parse", "--show-toplevel"], cwd: cwd)?.trimmingCharacters(in: .newlines)
            let list = top.map { t in names.map { Self.count($0, t) } }
            DispatchQueue.main.async {
                if let list { self.root = top ?? cwd; self.found[i] = list } else { self.error = "This folder is not a git repository, so there is nothing to search." }
            }
        }
    }

    static func count(_ name: String, _ top: String) -> UsedName {
        let out = runLocalNow("/usr/bin/git", ["-c", "core.quotepath=off", "grep", "-I", "-F", "-w", "-c", "-e", name], cwd: top, ok: [0, 1])
        var u = UsedName(name: name)
        u.failed = out == nil
        for l in (out ?? "").split(separator: "\n") {
            guard let c = l.lastIndex(of: ":"), let n = Int(l[l.index(after: c)...]) else { continue }
            u.files.append((String(l[..<c]), n))
            u.hits += n
        }
        if name.contains("/") { u.isFile = runLocalNow("/usr/bin/git", ["ls-files", "--", name, "**/" + name], cwd: top)?.isEmpty == false }
        u.files.sort { $0.count > $1.count }
        return u
    }
}

struct UsageButton: View {
    let call: CallModel
    @ObservedObject var st: Usage
    let i: Int
    var body: some View {
        LabPopover(title: "Where is it used?", icon: "scope", help: "Count the places that use the names in this question", onOpen: { st.load(call, i) }) {
            UsagePanel(st: st, i: i).frame(width: 520, height: 420)
        }
    }
}

struct UsagePanel: View {
    @ObservedObject var st: Usage
    let i: Int
    var body: some View {
        if let e = st.error { Text(e).foregroundColor(T.muted).padding(30) }
        else if let list = st.found[i] {
            let most = max(1, list.map(\.hits).max() ?? 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(list) { u in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(u.name).font(.body.monospaced().weight(.semibold)).lineLimit(1)
                                Spacer()
                                Text(u.failed ? "the search did not finish" : u.hits == 0 ? (u.isFile ? "a file, not named elsewhere" : "not in the code") : "\(u.hits) line\(u.hits == 1 ? "" : "s") in \(u.files.count) file\(u.files.count == 1 ? "" : "s")").foregroundColor(T.muted)
                            }
                            if u.hits > 0 {
                                GeometryReader { g in RoundedRectangle(cornerRadius: 3).fill(T.accent.opacity(0.7)).frame(width: max(4, g.size.width * CGFloat(u.hits) / CGFloat(most))) }.frame(height: 6)
                                ForEach(u.files.prefix(5), id: \.path) { f in
                                    HStack {
                                        Text(f.path).font(.caption.monospaced()).lineLimit(1).truncationMode(.head).foregroundColor(T.ink)
                                            .onTapGesture { if let link = EvidenceLinks.url(f.path, nil, root: st.root) { NSWorkspace.shared.open(link) } }.pointer()
                                        Spacer(); Text("\(f.count)").font(.caption.monospacedDigit()).foregroundColor(T.muted)
                                    }
                                }
                                if u.files.count > 5 { Text("and \(u.files.count - 5) more files").font(.caption).foregroundColor(T.muted) }
                            }
                        }
                    }
                }.padding(16)
            }
        } else { BusyLine(text: "Searching the code…") }
    }
}
