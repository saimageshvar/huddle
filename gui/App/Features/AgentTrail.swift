import SwiftUI

/// The agent's last steps as a timeline, read straight from its transcript.
struct AgentTrail: LabFeature {
    let title = "Agent trail"
    let blurb = "A Trail button shows what the agent did just before it asked: what it read, ran and changed, what failed, and when. Read from the transcript; no model call."
    let group = LabGroup.understand

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .header(_, let c) = slot, !c.request.transcriptPath.isEmpty else { return nil }
        return AnyView(TrailButton(call: c, st: c.lab(Trail.self)))
    }
}

struct TrailStep: Identifiable {
    enum Kind { case you, says, tool, edit, run, failed }
    let id: Int
    var kind: Kind
    var text: String
    var detail = ""
    var time: Date?
}

final class Trail: LabState {
    @Published var steps: [TrailStep]?

    func load(_ path: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            // Pictures can fill the end of a transcript, so look further back until there is enough to show.
            var s: [TrailStep] = []
            for bytes in [600_000, 4_000_000, 20_000_000] {
                s = Trail.read(Transcript.tail(path, bytes: bytes))
                if s.count >= 40 { break }
            }
            DispatchQueue.main.async { self.steps = s }
        }
    }

    static func read(_ events: [[String: Any]], limit: Int = 60) -> [TrailStep] {
        var out: [TrailStep] = []
        var byTool: [String: Int] = [:]
        func add(_ k: TrailStep.Kind, _ t: String, _ d: String = "", _ at: Date?) { out.append(TrailStep(id: out.count, kind: k, text: t, detail: d, time: at)) }
        func line(_ s: String) -> String { String(s.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").first ?? "").prefix(220).description }
        for e in events where e["isSidechain"] as? Bool != true && e["isMeta"] as? Bool != true {
            let at = Transcript.date(e), type = e["type"] as? String
            for c in Transcript.content(e) {
                switch (type, c["type"] as? String) {
                case ("user", "text"):
                    let t = line(c["text"] as? String ?? "")
                    if !t.isEmpty && !t.hasPrefix("<") { add(.you, t, "", at) }
                case ("assistant", "text"):
                    let t = line(c["text"] as? String ?? "")
                    if !t.isEmpty { add(.says, t, "", at) }
                case ("assistant", "tool_use"):
                    let name = c["name"] as? String ?? "", input = c["input"] as? [String: Any] ?? [:]
                    if name == "AskUserQuestion" { continue }
                    if let id = c["id"] as? String { byTool[id] = out.count }
                    if ["Edit", "Write", "MultiEdit"].contains(name), let p = input["file_path"] as? String { add(.edit, (name == "Write" ? "Wrote " : "Edited ") + (p as NSString).lastPathComponent, p, at) }
                    else if name == "Bash" { add(.run, input["description"] as? String ?? line(input["command"] as? String ?? "Ran a command"), line(input["command"] as? String ?? ""), at) }
                    else { add(.tool, SideAgent.toolLabel(name, input), "", at) }
                case ("user", "tool_result"):
                    if c["is_error"] as? Bool == true, let id = c["tool_use_id"] as? String, let k = byTool[id] {
                        out[k].kind = .failed
                        let text = c["content"] as? String ?? ((c["content"] as? [[String: Any]])?.first?["text"] as? String ?? "")
                        out[k].detail = line(text)
                    }
                default: break
                }
            }
        }
        return Array(out.suffix(limit))
    }
}

struct TrailButton: View {
    let call: CallModel
    @ObservedObject var st: Trail
    var body: some View {
        LabPopover(title: "Trail", icon: "point.topleft.down.to.point.bottomright.curvepath", help: "What the agent did before it asked",
                   onOpen: { st.load(call.request.transcriptPath) }) { TrailPanel(st: st).frame(width: 520, height: 500) }
    }
}

struct TrailPanel: View {
    @ObservedObject var st: Trail
    var body: some View {
        if let steps = st.steps {
            if steps.isEmpty { Text("The transcript has no steps to show yet.").foregroundColor(T.muted).padding(30) }
            else {
                ScrollViewReader { p in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) { ForEach(steps) { s in row(s) } }.padding(16)
                        Color.clear.frame(height: 1).id("end")
                    }.onAppear { p.scrollTo("end") }
                }
            }
        } else { BusyLine(text: "Reading the transcript…") }
    }

    func row(_ s: TrailStep) -> some View {
        let (icon, tint): (String, Color) = switch s.kind {
        case .you: ("person.fill", T.accent)
        case .says: ("text.bubble", T.ink)
        case .tool: ("magnifyingglass", T.muted)
        case .edit: ("pencil", T.done)
        case .run: ("terminal", T.muted)
        case .failed: ("xmark.octagon.fill", .red)
        }
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundColor(tint).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(s.text).fontWeight(s.kind == .you || s.kind == .says ? .medium : .regular).fixedSize(horizontal: false, vertical: true)
                if !s.detail.isEmpty && s.detail != s.text { Text(s.detail).font(.caption.monospaced()).foregroundColor(s.kind == .failed ? .red : T.muted).lineLimit(2).truncationMode(.middle) }
            }
            Spacer(minLength: 6)
            if let t = s.time { Text(hhmm(t)).font(.caption.monospacedDigit()).foregroundColor(T.muted) }
        }.padding(.vertical, 5)
    }
}
