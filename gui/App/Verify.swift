import SwiftUI

/// Verify a claim: send the assistant to check an option or a reply against the code, the transcript and git.
extension CallModel {
    var chatBusy: Bool { threads.contains { $0.contains { $0.live } } }

    private func verify(_ qi: Int, _ shown: String, _ what: String) {
        guard live, !chatBusy else { return }
        if LayoutState.shared.chatCollapsed { withAnimation(Motion.quick) { LayoutState.shared.chatCollapsed = false } }
        let brief = """
        Verify this claim before the user relies on it: \(what)
        Check it yourself against the code (Grep, Read), the main agent's transcript and git history as needed. Reply with a verdict first (Holds, Partly holds, Does not hold, or Could not check), then the evidence with file:line or the transcript excerpt, then what it means for the user's choice. Say plainly what you could not check.
        """
        sendChat(qi, shown, body: brief)
    }

    func compareOptions(_ qi: Int) {
        guard live, !chatBusy else { return }
        let brief = "Compare the options of this question side by side in one Markdown table: one row per option (its number as shown, and a short label) and columns for what it costs, what could break, how easy it is to undo, and how well it fits what the user and the transcript say they want. Keep cells short; give a reason, not just a rating. Under the table, say which option holds up best and why in two sentences."
        sendChat(qi, "Compare the options side by side", body: brief)
    }

    func verifyOption(_ qi: Int, _ oi: Int) {
        let o = request.questions[qi].options[oi]
        verify(qi, "Verify option \(oi + 1). \(cleanLabel(o.label).0)", "option \(oi + 1)) \(o.label): \(o.description ?? "")")
    }

    func verifyReply(_ qi: Int, _ text: String) {
        verify(qi, "Verify your last answer", "the claims in your earlier reply:\n\"\"\"\n\(String(text.prefix(3000)))\n\"\"\"")
    }
}

struct VerifyOptionButton: View {
    @ObservedObject var call: CallModel
    @ObservedObject var labs = Labs.shared
    let i: Int
    let oi: Int
    var body: some View {
        if labs.enabled.contains(.checkClaim) && call.live {
            Button { call.verifyOption(i, oi) } label: {
                HStack(spacing: 4) { Image(systemName: "magnifyingglass"); Text("Fact-check") }
                    .font(.caption.weight(.bold)).foregroundColor(T.accent).padding(.horizontal, 6).padding(.vertical, 3)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(T.accent.opacity(0.7))).hoverTint(6).fixedSize()
            }.buttonStyle(.plain).pointer().disabled(call.chatBusy)
            .help("Fact-check: the assistant checks this option's claims against the code and transcript")
        }
    }
}

/// Option, but…: start a Something else answer from an option, for "this, with one change".
extension CallModel {
    func optionBut(_ qi: Int, _ oi: Int) {
        let o = otherIndex(qi)
        let starts = request.questions[qi].options.map { cleanLabel($0.label).0 + ", but " }
        let typed = q[qi].other.trimmingCharacters(in: .whitespacesAndNewlines)
        if typed.isEmpty || starts.contains(where: { $0.trimmingCharacters(in: .whitespaces) == typed }) { q[qi].other = starts[oi] }
        if request.questions[qi].multiSelect ?? false { q[qi].picked.insert(o) } else { q[qi].picked = [o]; q[qi].previewOpen = nil }
        focusField("q\(qi).other")
    }
}

struct OptionButButton: View {
    @ObservedObject var call: CallModel
    @ObservedObject var labs = Labs.shared
    let i: Int
    let oi: Int
    var body: some View {
        if labs.enabled.contains(.optionBut) && call.live {
            Button { animate { call.optionBut(i, oi) } } label: {
                HStack(spacing: 4) { Image(systemName: "pencil.line"); Text("This, but…") }
                    .font(.caption).foregroundColor(T.muted).padding(.horizontal, 6).padding(.vertical, 3)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(T.border)).hoverTint(6).fixedSize()
            }.buttonStyle(.plain).pointer().help("Answer with this option plus a change of your own")
        }
    }
}
