import SwiftUI

/// Live suggested note: the `Note:` section of the newest reply, offered in grey until you take it or wave it off.
extension CallModel {
    func ghostNote(_ qi: Int) -> String? {
        guard live, let m = threads[qi].last(where: { !$0.mine && $0.action == nil && !$0.failed }), !m.live,
              let n = noteSection(splitPick(m.text, call: self).0) else { return nil }
        let have = q[qi].note.trimmingCharacters(in: .whitespacesAndNewlines)
        return n == have || q[qi].note.contains(n) || ghostDismissed[qi] == n ? nil : n
    }

    func acceptGhost(_ qi: Int, _ text: String) {
        ghostDismissed[qi] = text
        q[qi].noteBackup = q[qi].note
        q[qi].note = q[qi].note.isEmpty ? text : q[qi].note + "\n" + text
        q[qi].noteEdited = false
        q[qi].drafted = true
        cueNote(qi, "Added the suggested note to Q\(qi + 1)")
    }
}

struct GhostNoteView: View {
    @ObservedObject var call: CallModel
    @ObservedObject var labs = Labs.shared
    let i: Int
    var body: some View {
        if labs.enabled.contains(.ghostNote), let g = call.ghostNote(i) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                    Text("Suggested note").fontWeight(.semibold)
                    Spacer()
                    LinkButton(title: call.q[i].note.isEmpty ? "Use it" : "Add to note") { animate { call.acceptGhost(i, g) } }
                    LinkButton(title: "Dismiss") { animate { call.ghostDismissed[i] = g } }
                }.foregroundColor(T.muted)
                Text(g).foregroundColor(T.muted).italic().fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(T.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            .transition(.opacity)
        }
    }
}
