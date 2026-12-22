import SwiftUI

/// What the agent will most likely do next if you send this answer, before you send it.
struct FlightPlan: LabFeature {
    let title = "What happens next"
    let blurb = "For the option you picked, shows the steps the agent will most likely take, the files it will touch, and how to undo it, before you send."
    let group = LabGroup.understand
    let usesTokens = true

    func view(_ slot: LabSlot) -> AnyView? {
        switch slot {
        case .tools(let c, let i): return AnyView(FlightButton(call: c, st: c.lab(Flights.self), i: i))
        case .answers(let c, let i): return AnyView(FlightCard(call: c, st: c.lab(Flights.self), i: i))
        default: return nil
        }
    }
}

struct Flight { var steps: [String]; var files: [String]; var size: String; var undo: String; var surprise: String }

final class Flights: LabState {
    /// Kept by the exact answer and note they were made for, so a changed answer never shows an old plan.
    @Published var plans: [String: Flight] = [:]
    @Published var busy: String?
    @Published var error: String?

    func key(_ c: CallModel, _ i: Int) -> String { "\(i)\u{1}" + c.answerText(i) + "\u{1}" + c.q[i].note }

    func plan(_ c: CallModel, _ i: Int) {
        let k = key(c, i)
        guard busy == nil, plans[k] == nil else { return }
        busy = k; error = nil
        let prompt = """
        The user is about to answer Q\(i + 1) with: "\(c.answerText(i))"\(c.q[i].note.isEmpty ? "" : " and the note: \"\(c.q[i].note)\""). Assume the answers have been sent. Predict the work the agent does next because of this one; leave out how it handles the other questions. Base it on the transcript and the code: name real files that exist. Say what you are unsure of rather than inventing detail.

        """ + c.checkContext(i)
        let schema: [String: Any] = ["type": "object", "required": ["steps", "files", "size", "undo", "surprise"], "properties": [
            "steps": ["type": "array", "maxItems": 6, "items": ["type": "string"], "description": "Short plain sentences in order."],
            "files": ["type": "array", "maxItems": 10, "items": ["type": "string"], "description": "Paths relative to the working directory."],
            "size": ["type": "string", "enum": ["small", "medium", "large"]],
            "undo": ["type": "string", "description": "One sentence: how hard it is to take back, and how."],
            "surprise": ["type": "string", "description": "One sentence on the part the user is least likely to expect, or empty."]]]
        c.labCheck("flight\(i)", prompt, schema: schema, reads: true, model: "sonnet") { [weak self] d, err in
            guard let self else { return }
            self.busy = nil
            guard let steps = d?["steps"] as? [String], !steps.isEmpty else { self.error = err ?? "No plan came back."; return }
            self.plans[k] = Flight(steps: steps, files: d?["files"] as? [String] ?? [], size: d?["size"] as? String ?? "", undo: d?["undo"] as? String ?? "", surprise: d?["surprise"] as? String ?? "")
        }
    }
}

struct FlightButton: View {
    @ObservedObject var call: CallModel
    @ObservedObject var st: Flights
    let i: Int
    var body: some View {
        let ready = call.answered(i)
        LabButton(title: "What happens next?", icon: "arrow.triangle.turn.up.right.diamond", active: st.plans[st.key(call, i)] != nil) { animate { st.plan(call, i) } }
            .disabled(!ready || st.busy != nil).opacity(ready ? 1 : 0.5)
            .help(ready ? "What the agent will likely do with this answer" : "Pick an answer first")
    }
}

struct FlightCard: View {
    @ObservedObject var call: CallModel
    @ObservedObject var st: Flights
    let i: Int
    var body: some View {
        let k = st.key(call, i)
        if st.busy == k { BusyLine(text: "Working out what the agent would do…") }
        else if let f = st.plans[k] {
            LabCardBox(icon: "arrow.triangle.turn.up.right.diamond", title: "What happens next", onClose: { animate { st.plans[k] = nil } }) {
                ForEach(Array(f.steps.enumerated()), id: \.offset) { n, s in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(n + 1)").font(.caption.monospacedDigit().weight(.semibold)).foregroundColor(T.accent).frame(width: 14)
                        Text(s).fixedSize(horizontal: false, vertical: true)
                    }.font(.callout)
                }
                if !f.files.isEmpty {
                    FlowRow(spacing: 6) {
                        ForEach(f.files, id: \.self) { p in
                            let there = FileManager.default.fileExists(atPath: p.hasPrefix("/") ? p : call.request.cwd + "/" + p)
                            HStack(spacing: 4) { Image(systemName: there ? "doc.text" : "doc.badge.plus"); Text((p as NSString).lastPathComponent) }
                                .font(.caption.monospaced()).padding(.horizontal, 6).padding(.vertical, 2)
                                .overlay(RoundedRectangle(cornerRadius: 4).stroke(T.border)).help(there ? p : p + " (does not exist yet)")
                        }
                    }
                }
                if !f.surprise.isEmpty { Label(f.surprise, systemImage: "exclamationmark.bubble").font(.callout).foregroundColor(T.note).fixedSize(horizontal: false, vertical: true) }
                Text([f.size.isEmpty ? "" : f.size.capitalized + " change.", f.undo].filter { !$0.isEmpty }.joined(separator: " ")).font(.caption).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
            }
        } else if let e = st.error { Text(e).font(.callout).foregroundColor(T.muted) }
    }
}
