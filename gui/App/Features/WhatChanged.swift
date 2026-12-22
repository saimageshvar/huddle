import SwiftUI

/// The uncommitted changes in the agent's working tree, beside the question about them.
struct WhatChanged: LabFeature {
    let title = "What changed so far"
    let blurb = "A Changes button shows the agent's uncommitted edits as a diff, with the files this session touched first. Reads git on your Mac; no model call."
    let group = LabGroup.understand

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .header(_, let c) = slot else { return nil }
        return AnyView(ChangesButton(call: c, st: c.lab(Changes.self)))
    }
}

struct FileChange: Identifiable, Equatable {
    var path: String
    var added = 0, removed = 0
    var untracked = false
    var mine = false
    var patch = ""
    var id: String { path }
}

final class Changes: LabState {
    @Published var files: [FileChange]?
    @Published var selected: String?
    @Published var error: String?

    func load(_ c: CallModel) {
        let cwd = c.request.cwd, transcript = c.request.transcriptPath
        DispatchQueue.global(qos: .userInitiated).async {
            let found = Changes.read(cwd, touched: Changes.touched(transcript))
            DispatchQueue.main.async {
                self.files = found ?? []
                self.error = found == nil ? "This folder is not a git repository, or git could not read it in time." : nil
                if !(found ?? []).contains(where: { $0.path == self.selected }) { self.selected = found?.first?.path }
            }
        }
    }

    static func read(_ cwd: String, touched: Set<String>) -> [FileChange]? {
        guard let top = runLocalNow("/usr/bin/git", ["rev-parse", "--show-toplevel"], cwd: cwd)?.trimmingCharacters(in: .newlines), !top.isEmpty else { return nil }
        let base = runLocalNow("/usr/bin/git", ["rev-parse", "--verify", "-q", "HEAD"], cwd: top) == nil ? "--cached" : "HEAD"
        guard let diff = runLocalNow("/usr/bin/git", ["-c", "core.quotepath=off", "diff", base, "--no-color", "--no-ext-diff"], cwd: top) else { return nil }
        var out = parse(diff)
        for p in (runLocalNow("/usr/bin/git", ["ls-files", "--others", "--exclude-standard", "-z"], cwd: top) ?? "").split(separator: "\0").prefix(200) {
            let text = (try? FileHandle(forReadingFrom: URL(fileURLWithPath: top + "/" + p)))?.readData(ofLength: 60_000) ?? Data()
            let body = text.contains(0) ? "(binary file)" : String(decoding: text, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false).map { "+" + $0 }.joined(separator: "\n")
            out.append(FileChange(path: String(p), added: text.contains(0) ? 0 : body.split(separator: "\n").count, untracked: true, patch: body))
        }
        for k in out.indices { out[k].mine = touched.contains(top + "/" + out[k].path) || touched.contains((top as NSString).resolvingSymlinksInPath + "/" + out[k].path) }
        return out.filter { $0.mine } + out.filter { !$0.mine }
    }

    static func parse(_ diff: String) -> [FileChange] {
        var out: [FileChange] = []
        var lines: [Substring] = []
        func close() { if !out.isEmpty { out[out.count - 1].patch = lines.joined(separator: "\n") }; lines = [] }
        var inHunk = false
        for l in diff.split(separator: "\n", omittingEmptySubsequences: false) {
            if l.hasPrefix("diff --git ") {
                close(); inHunk = false
                out.append(FileChange(path: l.range(of: " b/", options: .backwards).map { String(l[$0.upperBound...]) } ?? String(l)))
                continue
            }
            guard !out.isEmpty else { continue }
            if l.hasPrefix("@@") { inHunk = true }
            guard inHunk else { if l.hasPrefix("Binary") || l.hasPrefix("rename") || l.hasPrefix("deleted") { lines.append(l) }; continue }
            if l.hasPrefix("+") { out[out.count - 1].added += 1 } else if l.hasPrefix("-") { out[out.count - 1].removed += 1 }
            lines.append(l)
        }
        close()
        return out
    }

    /// Files this session edited, from the edit tools in its transcript.
    static func touched(_ transcript: String) -> Set<String> {
        var out = Set<String>()
        for e in Transcript.tail(transcript, bytes: 8_000_000) where e["type"] as? String == "assistant" {
            for c in Transcript.content(e) where c["type"] as? String == "tool_use" && ["Edit", "Write", "MultiEdit", "NotebookEdit"].contains(c["name"] as? String ?? "") {
                let i = c["input"] as? [String: Any]
                if let p = i?["file_path"] as? String ?? i?["notebook_path"] as? String { out.insert(p) }
            }
        }
        return out
    }
}

struct ChangesButton: View {
    let call: CallModel
    @ObservedObject var st: Changes
    var body: some View {
        LabPopover(title: st.files.map { $0.isEmpty ? "No changes" : "Changes \($0.count)" } ?? "Changes", icon: "plusminus",
                   help: "Uncommitted changes in \(call.repo)", onOpen: { st.load(call) }) { ChangesPanel(st: st).frame(width: 820, height: 520) }
            .onAppear { if st.files == nil { st.load(call) } }
    }
}

struct ChangesPanel: View {
    @ObservedObject var st: Changes
    var body: some View {
        let files = st.files ?? []
        if let e = st.error { Text(e).foregroundColor(T.muted).padding(30) }
        else if st.files == nil { BusyLine(text: "Reading git…") }
        else if files.isEmpty { Text("Nothing is uncommitted right now.").foregroundColor(T.muted).padding(30) }
        else {
            HStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        group("By this session", files.filter { $0.mine })
                        group(files.contains { $0.mine } ? "Other changes" : "Changed files", files.filter { !$0.mine })
                    }.padding(10)
                }.frame(width: 270).background(T.faint)
                Divider()
                DiffLines(patch: files.first { $0.path == st.selected }?.patch ?? "")
            }
        }
    }

    @ViewBuilder func group(_ title: String, _ fs: [FileChange]) -> some View {
        if !fs.isEmpty {
            Text(title).font(.caption.weight(.semibold)).foregroundColor(T.muted).padding(.top, 6).padding(.leading, 8)
            ForEach(fs) { f in
                Button { st.selected = f.path } label: {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text((f.path as NSString).lastPathComponent).lineLimit(1)
                            let dir = (f.path as NSString).deletingLastPathComponent
                            if !dir.isEmpty { Text(dir).font(.caption).foregroundColor(T.muted).lineLimit(1).truncationMode(.head) }
                        }
                        Spacer(minLength: 4)
                        if f.untracked { Text("new").font(.caption).foregroundColor(T.done) }
                        else { Text("+\(f.added)").foregroundColor(T.done).font(.caption.monospacedDigit()); Text("−\(f.removed)").foregroundColor(.red).font(.caption.monospacedDigit()) }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(st.selected == f.path ? T.accent.opacity(0.14) : Color.clear))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).pointer()
            }
        }
    }
}

struct DiffLines: View {
    let patch: String
    var body: some View {
        let lines = patch.split(separator: "\n", omittingEmptySubsequences: false).prefix(3000).map(String.init)
        ScrollView([.vertical, .horizontal]) {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                    Text(l.isEmpty ? " " : l).font(.system(.callout, design: .monospaced)).fixedSize()
                        .foregroundColor(l.hasPrefix("@@") ? T.accent : .primary)
                        .padding(.horizontal, 10).frame(minWidth: 540, alignment: .leading)
                        .background(l.hasPrefix("+") ? T.done.opacity(0.14) : l.hasPrefix("-") ? Color.red.opacity(0.12) : l.hasPrefix("@@") ? T.faint : Color.clear)
                }
            }.padding(.vertical, 8).textSelection(.enabled)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
