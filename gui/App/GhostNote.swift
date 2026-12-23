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
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: "sparkle").font(.system(size: 13, weight: .medium)).foregroundColor(T.ai).frame(width: 16, height: 18)
                VStack(alignment: .leading, spacing: 3) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { title.fixedSize(); Spacer(minLength: 0); links(g) }
                        VStack(alignment: .leading, spacing: 3) { title; links(g) }
                    }
                    Text(g).type(.body).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12).padding(.vertical, 4)
            .transition(.opacity)
        }
    }

    var title: some View { Text("Suggested note").font(.system(size: 12, weight: .medium)).foregroundColor(T.muted) }

    func links(_ g: String) -> some View {
        HStack(spacing: 12) {
            LinkButton(title: call.q[i].note.isEmpty ? "Use it" : "Add to note") { animate { call.acceptGhost(i, g) } }.fixedSize()
            LinkButton(title: "Not now") { animate { call.ghostDismissed[i] = g } }.fixedSize()
        }
    }
}
