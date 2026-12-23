import SwiftUI

struct CallBrief {
    var loading = true
    var points: [(q: Int, text: String)] = []
    var story: String? = nil
    var error: String? = nil
    var skipped = false
    /// What the read was asked for, so a lab switched on later gets its part.
    var hadPoints = false
    var hadStory = false
}

/// "You should know" (and "Story so far"): one background read of the transcript when the question is first shown.
extension CallModel {
    /// Free local check: short, low-stakes question sets skip the deep read.
    var looksSimple: Bool {
        let qs = request.questions
        let risky = ["delete", "drop", "migrat", "prod", "force", "remove", "irreversib", "secret", "deploy", "reset",
                     "overwrite", "rollback", "schema", "security", "auth", "billing", "data loss", "breaking"]
        let text = qs.map { q in q.question + " " + q.options.map { $0.label + " " + ($0.description ?? "") }.joined(separator: " ") }
            .joined(separator: " ").lowercased()
        return qs.count <= 2 && !risky.contains { text.contains($0) } && qs.allSatisfy { q in
            q.options.count <= 3 && q.question.count <= 240
                && q.options.allSatisfy { $0.preview == nil && $0.label.count + ($0.description?.count ?? 0) <= 140 }
        }
    }

    func startBrief(force: Bool = false) {
        let labPoints = Labs.on(.arrivalBrief), wantStory = Labs.on(.storySoFar)
        if force { guard brief?.skipped == true || brief?.error != nil, oneShots["brief"] == nil else { return }; brief = nil }
        else if let b = brief, !b.loading, b.error == nil, wantStory && !b.hadStory || labPoints && !b.hadPoints && !b.skipped { brief = nil }
        let skip = labPoints && !force && looksSimple
        let wantPoints = labPoints && !skip
        guard live, brief == nil, labPoints || wantStory else { return }
        guard wantPoints || wantStory else { brief = CallBrief(loading: false, skipped: true); return }
        brief = CallBrief(skipped: skip, hadPoints: wantPoints, hadStory: wantStory)
        var props: [String: Any] = [:]
        var required: [String] = []
        var asks: [String] = []
        if wantPoints {
            props["points"] = ["type": "array", "maxItems": 6, "items": ["type": "object", "required": ["q", "text"], "properties": [
                "q": ["type": "integer", "description": "Question number from 1, or 0 when it applies to all."],
                "text": ["type": "string", "description": "One plain sentence the user should know."]]]]
            required.append("points")
            asks.append("""
            "points": up to 6 things the user should know before answering that are easy to miss: what an option really costs or breaks, what the agent glossed over or assumed, a risk hidden in the wording, an earlier decision in the transcript that bears on it. Each one sentence, concrete, with the evidence in brief. Skip anything obvious from the question itself. An empty list is fine.
            """)
        }
        if wantStory {
            props["story"] = ["type": "string", "description": "Three short lines."]
            required.append("story")
            asks.append("\"story\": three short lines: what the agent was working on, what it changed so far (files), and what led it to ask now.")
        }
        let prompt = "An AI coding agent paused to ask the user the questions below. Read its transcript (Grep it and read the last part by offset; never read it whole) and the code as needed, then return:\n" + asks.joined(separator: "\n") + "\n\n" + checkContext(nil)
        let dir = (request.transcriptPath as NSString).deletingLastPathComponent
        oneShots["brief"] = OneShot.run(prompt, schema: ["type": "object", "required": required, "properties": props], cwd: request.cwd,
                                        readDirs: [request.cwd, dir], model: "sonnet") { [weak self] out in
            guard let self, self.live else { return }
            self.oneShots["brief"] = nil
            self.addCost(out.cost)
            var b = CallBrief(loading: false, skipped: skip, hadPoints: wantPoints, hadStory: wantStory)
            b.error = out.error
            b.points = ((out.data?["points"] as? [[String: Any]]) ?? []).compactMap { p in
                guard let t = p["text"] as? String, !t.isEmpty else { return nil }
                return (q: (p["q"] as? Int ?? 0) - 1, text: t)
            }
            b.story = (out.data?["story"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            withAnimation(Motion.gentle) { self.brief = b }
        }
        if oneShots["brief"] == nil { brief?.loading = false; brief?.error = "Could not start the check." }
    }

    /// Sent once with the next chat message so the assistant builds on the brief instead of repeating it.
    func takeBriefForChat() -> String {
        guard !briefSent, let b = brief, !b.loading, !b.points.isEmpty || b.story != nil else { return "" }
        briefSent = true
        var s = "\n\n<huddle_brief>Already shown to the user above the chat:\n"
        if let st = b.story { s += st + "\n" }
        s += b.points.map { "- " + ($0.q >= 0 ? "Q\($0.q + 1): " : "") + $0.text }.joined(separator: "\n")
        return s + "\n</huddle_brief>"
    }
}

struct BriefCard: View {
    @ObservedObject var call: CallModel
    @ObservedObject var labs = Labs.shared
    let i: Int
    var body: some View {
        VStack(spacing: 0) { content }
            .onAppear { call.startBrief() }
            .onChange(of: labs.enabled) { _ in call.startBrief() }
    }

    @ViewBuilder var content: some View {
        if let b = call.brief, labs.enabled.contains(.arrivalBrief) || labs.enabled.contains(.storySoFar) {
            let pts = labs.enabled.contains(.arrivalBrief) ? b.points.filter { $0.q < 0 || $0.q == i } : []
            if labs.enabled.contains(.arrivalBrief) && b.skipped && !b.loading {
                HStack(spacing: 6) {
                    Image(systemName: "lightbulb").foregroundColor(T.note)
                    Text("Looks simple, so You should know skipped the deep read.").foregroundColor(T.muted)
                    LinkButton(title: "Check anyway") { call.startBrief(force: true) }.fixedSize()
                }.font(.caption)
            } else if labs.enabled.contains(.arrivalBrief) && (b.loading || !pts.isEmpty || b.error != nil) {
                VStack(alignment: .leading, spacing: 8) {
                    if b.loading || !pts.isEmpty {
                        Label("You should know", systemImage: "lightbulb.fill").font(.caption.weight(.semibold)).foregroundColor(T.note)
                        if b.loading {
                            HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Reading the conversation…").foregroundColor(T.muted) }
                        }
                        ForEach(Array(pts.enumerated()), id: \.offset) { _, p in
                            HStack(alignment: .top, spacing: 6) { Text("•"); Text(inlineMarkdown(p.text)).fixedSize(horizontal: false, vertical: true) }.font(.callout)
                        }
                    }
                    if let e = b.error { HStack(spacing: 8) { Text(e).foregroundColor(T.muted); LinkButton(title: "Try again") { call.startBrief(force: true) } }.font(.caption) }
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(T.note.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(T.note.opacity(0.35)))
            }
        }
    }
}

/// Story so far: pinned above the chat, so it stays in view while the conversation scrolls.
struct StoryHeader: View {
    @ObservedObject var call: CallModel
    @ObservedObject var labs = Labs.shared
    @StateObject private var open = Flag(true)
    @StateObject private var whole = Flag()
    var body: some View {
        if labs.enabled.contains(.storySoFar), let b = call.brief, b.loading || b.story != nil {
            VStack(alignment: .leading, spacing: 6) {
                Button { withAnimation(Motion.quick) { open.on.toggle() } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "book")
                        Text("Story so far").fontWeight(.semibold)
                        if b.loading { ProgressView().controlSize(.mini) }
                        Spacer()
                        Image(systemName: open.on ? "chevron.up" : "chevron.down")
                    }.font(.caption).foregroundColor(T.muted).contentShape(Rectangle())
                }.buttonStyle(.plain).pointer()
                if open.on, let st = b.story {
                    Text(inlineMarkdown(st)).font(.callout).lineLimit(whole.on ? nil : 5).fixedSize(horizontal: false, vertical: true).transition(.opacity)
                    if st.count > 200 { LinkButton(title: whole.on ? "Show less" : "Show all") { withAnimation(Motion.quick) { whole.on.toggle() } } }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .background(T.page)
            .onAppear { call.startBrief() }
        }
    }
}
