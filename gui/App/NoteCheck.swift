import SwiftUI

/// Note check: on the Review page, read every note the way the agent will and flag vague or contradicting ones, with a rewrite.
extension CallModel {
    func checkNotes() {
        guard live, Labs.on(.noteCheck), q.contains(where: { !$0.note.isEmpty }) else { return }
        let at = q.indices.map { answerSignature($0) }
        let sig = (at + threads.map { "\($0.filter { $0.mine }.count)" }).joined(separator: "\u{2}")
        guard sig != noteCheckSig else { return }
        noteCheckSig = sig
        oneShots["notecheck"]?.cancel()
        let prompt = """
        The user is about to send these answers and notes to an AI coding agent. Read each non-empty note as that agent would and report only problems that would make it do the wrong thing:
        - wording with two plausible readings that lead to different work;
        - a note that contradicts its own picked answer or another note;
        - a change the user asked for in the chat, and did not take back, that the note leaves out.
        A short or informal note is fine when its meaning is clear. Quote the words you mean, exactly, in quote; list any other question it depends on in also.
        For each problem give a rewrite as the fix: fix_tool "set_note" and fix_args {"text": the full rewritten note, "mode": "replace"}, keeping the user's voice and meaning. If the notes are fine, return an empty list.

        """ + checkContext(nil)
        oneShots["notecheck"] = OneShot.run(prompt, schema: warningSchema, cwd: request.cwd) { [weak self] out in
            guard let self, self.live else { return }
            self.addCost(out.cost)
            guard self.noteCheckSig == sig else { return }
            self.oneShots["notecheck"] = nil
            guard out.data != nil else { self.noteCheckSig = ""; return }
            self.keepProven(parseWarnings(out.data, count: self.q.count)) { found in
                guard self.noteCheckSig == sig else { return }
                withAnimation(Motion.quick) { self.warnings = self.warnings.filter { $0.source != "notecheck" } + self.sourced(found, "notecheck", nil, at) }
            }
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
