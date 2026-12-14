import SwiftUI

enum ConfirmKind { case sendAnswers, dismiss }

struct ActionNote {
    var summary: String
    var undo: [(Int, QState)] = []
    var tab: Int? = nil
    var undone = false
    var confirm: ConfirmKind? = nil
    var resolution: String? = nil
}

/// What the side agent can do in the app. Each change is applied at once and recorded in the chat with a way back; sending anything outward only ever happens from a click.
extension CallModel {
    func stateText() -> String {
        var out = "<huddle_state>\n"
        out += "Tab shown: " + (tab < q.count ? "Q\(tab + 1)" : "Review") + " · send-back sheet: " + (sendBackOpen ? "open" : "closed") + "\n"
        for i in q.indices {
            let st = q[i]
            let opts = request.questions[i].options
            var picks = st.picked.sorted().map { $0 < opts.count ? "\(letter($0))) \(opts[$0].label)" : "other" }
            if st.picked.contains(otherIndex(i)) { picks = picks.map { $0 == "other" ? "other: \"\(clip(st.other, 80))\"" : $0 } }
            var line = "Q\(i + 1) [\(header(i))] \(request.questions[i].multiSelect == true ? "multi" : "single"): " + (picks.isEmpty ? "no answer" : picks.joined(separator: "; "))
            if !st.note.isEmpty { line += " · note: \"\(clip(st.note, 160))\"" }
            if st.flagged { line += " · flagged to send back" }
            out += line + "\n"
        }
        return out + "</huddle_state>"
    }

    private func clip(_ s: String, _ n: Int) -> String {
        let t = s.replacingOccurrences(of: "\n", with: " ")
        return t.count > n ? String(t.prefix(n)) + "…" : t
    }

    private func letter(_ i: Int) -> String { String(UnicodeScalar(UInt8(97 + i % 26))) }

    private func intArg(_ a: [String: Any], _ k: String) -> Int? {
        if let n = a[k] as? Int { return n }
        if let d = a[k] as? Double { return Int(d) }
        if let s = a[k] as? String { return Int(s.trimmingCharacters(in: CharacterSet(charactersIn: "Qq "))) }
        return nil
    }

    private func questionArg(_ a: [String: Any]) -> Int? {
        let n = intArg(a, "q") ?? (tab < q.count ? tab + 1 : nil)
        guard let n, (1...q.count).contains(n) else { return nil }
        return n - 1
    }

    private func optionIndex(_ qi: Int, _ s: String) -> Int? {
        let t = s.trimmingCharacters(in: CharacterSet(charactersIn: ") ")).lowercased()
        if t == "other" || t == "something else" { return otherIndex(qi) }
        guard t.count == 1, let v = t.unicodeScalars.first?.value, v >= 97, v < 123 else { return nil }
        let i = Int(v) - 97
        return i < request.questions[qi].options.count ? i : nil
    }

    private func record(_ summary: String, undo: [Int], tabBefore: Int?, before: [QState]) {
        var note = ActionNote(summary: summary)
        note.undo = zip(undo, before).map { ($0, $1) }
        note.tab = tabBefore
        insertAction(note)
    }

    private func insertAction(_ note: ActionNote) {
        let qi = min(lastChatQ, threads.count - 1)
        var m = ChatMsg(mine: false, text: "")
        m.action = note
        if let i = threads[qi].lastIndex(where: { $0.live }) { threads[qi].insert(m, at: i) } else { threads[qi].append(m) }
    }

    func perform(_ name: String, _ a: [String: Any]) -> (ok: Bool, text: String) {
        guard live else { return (false, "Rejected: this question is no longer waiting for an answer.") }
        if name == "get_state" { return (true, stateText()) }
        if name == "open_tab" { return openTab(a) }
        if name == "propose" { return propose(a) }
        guard let qi = questionArg(a) else { return (false, "Rejected: no such question. Use q between 1 and \(q.count).") }
        let before = q[qi]
        let tabBefore = tab
        let opts = request.questions[qi].options
        let multi = request.questions[qi].multiSelect ?? false
        switch name {
        case "select_options":
            let raw = (a["letters"] as? [String]) ?? (a["letter"] as? String).map { [$0] } ?? []
            let idx = raw.compactMap { optionIndex(qi, $0) }
            guard !raw.isEmpty, idx.count == raw.count else { return (false, "Rejected: unknown option letter. Q\(qi + 1) has a to \(letter(opts.count - 1)) and other.") }
            if !multi && idx.count > 1 { return (false, "Rejected: Q\(qi + 1) is single-select, so only one option can be picked.") }
            let mode = multi ? (a["mode"] as? String ?? "replace") : "replace"
            switch mode {
            case "add": q[qi].picked.formUnion(idx)
            case "remove": q[qi].picked.subtract(idx)
            default:
                q[qi].picked = Set(idx)
                if !multi { q[qi].previewOpen = opts.indices.contains(idx[0]) && opts[idx[0]].preview != nil ? idx[0] : nil }
            }
            if tab != qi { tab = qi }
            record("Selected \(answerText(qi).isEmpty ? "nothing" : answerText(qi)) on Q\(qi + 1)", undo: [qi], tabBefore: tabBefore, before: [before])
            let empty = q[qi].picked.contains(otherIndex(qi)) && q[qi].other.trimmingCharacters(in: .whitespaces).isEmpty
            return (true, "Applied. " + (empty ? "Something else is selected but its text is empty; call set_other. " : "") + stateText())
        case "set_other":
            guard let t = a["text"] as? String else { return (false, "Rejected: text is required.") }
            q[qi].other = t
            if t.trimmingCharacters(in: .whitespaces).isEmpty { q[qi].picked.remove(otherIndex(qi)) }
            else if multi { q[qi].picked.insert(otherIndex(qi)) } else { q[qi].picked = [otherIndex(qi)]; q[qi].previewOpen = nil }
            if tab != qi { tab = qi }
            record("Wrote “\(clip(t, 60))” as Something else on Q\(qi + 1)", undo: [qi], tabBefore: tabBefore, before: [before])
            return (true, "Applied. " + stateText())
        case "clear_answer":
            clear(qi)
            record("Cleared the answer on Q\(qi + 1)", undo: [qi], tabBefore: tabBefore, before: [before])
            return (true, "Applied. " + stateText())
        case "set_note":
            let t = (a["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return (false, "Rejected: the note text is empty.") }
            let append = a["mode"] as? String == "append" && !q[qi].note.isEmpty
            q[qi].noteBackup = q[qi].note
            q[qi].note = append ? q[qi].note + "\n" + t : t
            q[qi].noteEdited = false
            q[qi].draftStatus = nil
            cueNote(qi, "Note updated for Q\(qi + 1)")
            record((append ? "Added to the note on Q" : "Wrote the note on Q") + "\(qi + 1)", undo: [qi], tabBefore: tabBefore, before: [before])
            return (true, "Applied. " + stateText())
        case "toggle_preview":
            guard let l = a["letter"] as? String, let oi = optionIndex(qi, l), oi < opts.count, opts[oi].preview != nil else { return (false, "Rejected: that option has no preview.") }
            q[qi].previewOpen = (a["open"] as? Bool ?? (q[qi].previewOpen != oi)) ? oi : nil
            if tab != qi { tab = qi }
            return (true, "Applied.")
        case "flag_send_back":
            let r = (a["reason"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !r.isEmpty else { return (false, "Rejected: a reason is required.") }
            q[qi].flagged = true
            q[qi].reason = r
            record("Flagged Q\(qi + 1) to send back: “\(clip(r, 60))”", undo: [qi], tabBefore: tabBefore, before: [before])
            return (true, "Applied. Nothing was sent; the user still has to open Send back and confirm.")
        case "run_command":
            guard !threads[qi].isEmpty else { return (false, "Rejected: there is no discussion about Q\(qi + 1) yet.") }
            switch a["name"] as? String {
            case "draft_note":
                guard !q[qi].drafting else { return (false, "Rejected: a note is already being drafted.") }
                draftNote(qi, firm: true)
                return (true, "Started. The draft is written once this reply ends.")
            case "draft_reason":
                guard !q[qi].drafting else { return (false, "Rejected: a draft is already running.") }
                draftReason(qi)
                return (true, "Started.")
            default: return (false, "Rejected: name must be draft_note or draft_reason.")
            }
        default:
            return (false, "Rejected: unknown tool \(name).")
        }
    }

    private func openTab(_ a: [String: Any]) -> (ok: Bool, text: String) {
        let t = (a["target"] as? String ?? "").lowercased()
        let before = tab
        if t == "review" { tab = q.count }
        else if let n = Int(t.trimmingCharacters(in: CharacterSet(charactersIn: "q "))), (1...q.count).contains(n) { tab = n - 1 }
        else { return (false, "Rejected: target must be a question number or \"review\".") }
        if before != tab { record("Switched to " + (tab < q.count ? "Q\(tab + 1)" : "Review"), undo: [], tabBefore: before, before: []) }
        return (true, "Applied.")
    }

    private func propose(_ a: [String: Any]) -> (ok: Bool, text: String) {
        switch a["kind"] as? String {
        case "send_answers":
            var n = ActionNote(summary: "Send \(answeredCount) of \(q.count) answers to the agent?")
            n.confirm = .sendAnswers
            insertAction(n)
            return (true, "Waiting for the user to click Send on the card in the chat. Nothing has been sent.")
        case "dismiss":
            var n = ActionNote(summary: "Dismiss this question without answering?")
            n.confirm = .dismiss
            insertAction(n)
            return (true, "Waiting for the user to click Dismiss on the card in the chat. Nothing has been done yet.")
        case "send_back":
            guard let qi = questionArg(a) else { return (false, "Rejected: no such question.") }
            q[qi].flagged = true
            if let r = a["reason"] as? String, !r.trimmingCharacters(in: .whitespaces).isEmpty { q[qi].reason = r }
            withAnimation(Motion.quick) { sendBackOpen = true }
            return (true, "Opened the send-back sheet for the user to review and confirm. Nothing has been sent.")
        default:
            return (false, "Rejected: kind must be send_answers, send_back or dismiss.")
        }
    }

    func undoAction(_ qi: Int, _ id: UUID) {
        guard let i = threads[qi].firstIndex(where: { $0.id == id }), var n = threads[qi][i].action, !n.undone, live else { return }
        for (k, old) in n.undo {
            var s = old
            s.input = q[k].input; s.drafting = q[k].drafting; s.draftQueued = q[k].draftQueued; s.draftSeq = q[k].draftSeq
            q[k] = s
        }
        if let t = n.tab { tab = t }
        n.undone = true
        threads[qi][i].action = n
    }

    func resolveAction(_ qi: Int, _ id: UUID, accept: Bool) {
        guard let i = threads[qi].firstIndex(where: { $0.id == id }), var n = threads[qi][i].action, n.resolution == nil, live else { return }
        n.resolution = accept ? "Confirmed" : "Cancelled"
        threads[qi][i].action = n
        guard accept else { return }
        switch n.confirm {
        case .sendAnswers: respondHandler?(answerResponse())
        case .dismiss: respondHandler?(Response(kind: "dismiss", answers: nil, annotations: nil, reason: nil))
        case nil: break
        }
    }
}

struct ActionRow: View {
    @ObservedObject var call: CallModel
    let i: Int
    let msg: ChatMsg
    var body: some View {
        if let n = msg.action {
            HStack(spacing: 8) {
                Image(systemName: n.confirm == nil ? "wand.and.stars" : "questionmark.circle").foregroundColor(T.accent)
                Text(n.summary).font(.callout).foregroundColor(n.undone ? T.muted : T.ink).strikethrough(n.undone)
                Spacer(minLength: 8)
                if n.confirm != nil {
                    if let r = n.resolution { Text(r).font(.caption).foregroundColor(T.muted) }
                    else if call.live {
                        LinkButton(title: "Cancel") { call.resolveAction(i, msg.id, accept: false) }
                        LinkButton(title: n.confirm == .dismiss ? "Dismiss" : "Send") { call.resolveAction(i, msg.id, accept: true) }
                    }
                } else if n.undone {
                    Text("Undone").font(.caption).foregroundColor(T.muted)
                } else if call.live {
                    LinkButton(title: "↩ Undo") { call.undoAction(i, msg.id) }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10).fill(T.accent.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(T.accent.opacity(0.35)))
        }
    }
}
