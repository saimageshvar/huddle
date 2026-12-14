import SwiftUI

/// Note check: on the Review page, read every note the way the agent will and flag vague or contradicting ones, with a rewrite.
extension CallModel {
    func checkNotes() {
        guard live, Labs.on(.noteCheck), q.contains(where: { !$0.note.isEmpty }) else { return }
        let sig = q.indices.map { answerText($0) + "\u{1}" + q[$0].note }.joined(separator: "\u{2}")
        guard sig != noteCheckSig else { return }
        noteCheckSig = sig
        oneShots["notecheck"]?.cancel()
        let prompt = """
        The user is about to send these answers and notes to an AI coding agent. Read each non-empty note as that agent would and report only real problems:
        - vague wording the agent could misread ("fix it properly", "the usual way");
        - a note that contradicts its own picked answer or another note;
        - a caveat or change agreed in the chat that the note leaves out.
        For each problem give a rewrite as the fix: fix_tool "set_note" and fix_args {"text": the full rewritten note, "mode": "replace"}, keeping the user's voice and meaning. If the notes are fine, return an empty list.

        """ + checkContext(nil)
        oneShots["notecheck"] = OneShot.run(prompt, schema: warningSchema, cwd: request.cwd) { [weak self] out in
            guard let self, self.live else { return }
            self.oneShots["notecheck"] = nil
            self.addCost(out.cost)
            let found = parseWarnings(out.data, count: self.q.count).map { SourcedWarning(source: "notecheck", w: $0) }
            withAnimation(Motion.quick) { self.warnings = self.warnings.filter { $0.source != "notecheck" } + found }
        }
    }
}

struct NoteCheckBanner: View {
    @ObservedObject var call: CallModel
    @ObservedObject var labs = Labs.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if labs.enabled.contains(.noteCheck) && call.oneShots["notecheck"] != nil {
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Checking your notes…").foregroundColor(T.muted) }
            }
            ForEach(0..<call.q.count, id: \.self) { i in WarningList(call: call, i: i) }
        }
        .onAppear { call.checkNotes() }
    }
}
