import SwiftUI

enum ConfirmKind: Equatable {
    case sendAnswers, dismiss, rule(String)
    var outward: Bool { self == .sendAnswers || self == .dismiss }
}

struct ActionNote {
    var summary: String
    var changes: [(q: Int, before: QState, after: QState)] = []
    var tab: Int? = nil
    var closesSheet = false
    var undone = false
    var confirm: ConfirmKind? = nil
    var resolution: String? = nil
    var turn: Int? = nil
}

/// What the side agent can do in the app. Each change is applied at once and recorded in the chat with a way back; sending anything outward only ever happens from a click.
extension CallModel {
    /// Full state for tool results: nothing clipped, so the agent can read a whole note.
    func stateText() -> String {
        var out = "<huddle_state>\nTab shown: " + (tab < q.count ? "Q\(tab + 1)" : "Review") + " · send-back sheet: " + (sendBackOpen ? "open" : "closed") + "\n"
        for i in q.indices {
            let st = q[i]
            let opts = request.questions[i].options
            let picks = st.picked.sorted().map { $0 < opts.count ? "\(letter($0))) \(opts[$0].label)" : "other: \"\(st.other)\"" }
            var line = "Q\(i + 1) [\(header(i))] \(request.questions[i].multiSelect == true ? "multi" : "single"): " + (picks.isEmpty ? "no answer" : picks.joined(separator: "; "))
            if !st.picked.contains(otherIndex(i)) && !st.other.isEmpty { line += " · unselected Something else text: \"\(st.other)\"" }
            if !st.note.isEmpty { line += " · note: \"\(st.note)\"" }
            if st.flagged { line += " · flagged to send back" + (st.reason.isEmpty ? "" : ": \"\(st.reason)\"") }
            if st.drafting { line += " · a draft is being written" }
            out += line + "\n"
        }
        return out + "</huddle_state>"
    }

    /// The short block that ends every chat message; clipped fields say their full length, and `get_state` gives the rest.
    func turnBlock() -> String {
        var out = "<huddle_state>\ntab=" + (tab < q.count ? "Q\(tab + 1)" : "Review") + " answered=\(answeredCount)/\(q.count)" + (sendBackOpen ? " sheet=open" : "") + "\n"
        for i in q.indices {
            let st = q[i]
            let picks = st.picked.sorted().map { $0 < request.questions[i].options.count ? letter($0) : "other" }
            var parts = ["Q\(i + 1)", "picked=" + (picks.isEmpty ? "-" : picks.joined(separator: ","))]
            if !st.other.isEmpty || st.picked.contains(otherIndex(i)) { parts.append(field("other", st.other, 120)) }
            if !st.note.isEmpty { parts.append(field("note", st.note, 120)) }
            if st.flagged { parts.append("flagged"); if !st.reason.isEmpty { parts.append(field("reason", st.reason, 80)) } }
            if st.drafting { parts.append("drafting") }
            out += parts.joined(separator: " ") + "\n"
        }
        return out + "</huddle_state>"
    }

    private func field(_ name: String, _ s: String, _ n: Int) -> String {
        let t = s.replacingOccurrences(of: "\n", with: " ")
        return t.count > n ? "\(name)[\(t.count)]=\"\(t.prefix(n))…\"" : "\(name)=\"\(t)\""
    }

    private func clip(_ s: String, _ n: Int) -> String {
        let t = s.replacingOccurrences(of: "\n", with: " ")
        return t.count > n ? String(t.prefix(n)) + "…" : t
    }

    private func letter(_ i: Int) -> String { "\(i + 1)" }

    private func intArg(_ a: [String: Any], _ k: String) -> Int? {
        if let n = a[k] as? Int { return n }
        if let d = a[k] as? Double { return Int(d) }
        if let s = a[k] as? String { return Int(s.trimmingCharacters(in: CharacterSet(charactersIn: "Qq ")))  }
        return nil
    }

    /// The question named by `q`, else the one this chat is about, so a tab change while the agent works cannot redirect an edit.
    private func questionArg(_ a: [String: Any]) -> Int? {
        let n = intArg(a, "q") ?? (lastChatQ + 1)
        guard (1...q.count).contains(n) else { return nil }
        return n - 1
    }

    /// An option by its number as shown ("2"), its label, or a legacy letter ("b"); "other" is Something else.
    private func optionIndex(_ qi: Int, _ raw: String) -> Int? {
        let t = raw.trimmingCharacters(in: CharacterSet(charactersIn: ") .")).lowercased()
        let opts = request.questions[qi].options
        if t == "other" || t == "something else" { return otherIndex(qi) }
        if let n = Int(t) { return (1...opts.count).contains(n) ? n - 1 : nil }
        if t.count == 1, let v = t.unicodeScalars.first?.value, v >= 97, v < 123, Int(v) - 97 < opts.count { return Int(v) - 97 }
        return opts.firstIndex { cleanLabel($0.label).0.lowercased() == t || $0.label.lowercased() == t }
    }

    private func lettersArg(_ a: [String: Any]) -> [String] {
        let v = a["options"] ?? a["option"] ?? a["letters"] ?? a["letter"]
        if let arr = v as? [Any] { return arr.map { String(describing: $0) } }
        if let one = v { return [String(describing: one)] }
        return []
    }

    private func record(_ summary: String, _ changes: [(Int, QState, QState)] = [], tabBefore: Int? = nil, closesSheet: Bool = false) {
        var note = ActionNote(summary: summary)
        note.changes = changes.map { (q: $0.0, before: $0.1, after: $0.2) }
        note.tab = tabBefore
        note.closesSheet = closesSheet
        insertAction(note)
    }

    func insertConfirm(_ note: ActionNote) { insertAction(note) }

    private func insertAction(_ note: ActionNote) {
        let qi = min(lastChatQ, threads.count - 1)
        if note.confirm?.outward == true {
            for k in threads.indices { for j in threads[k].indices where threads[k][j].action?.confirm?.outward == true && threads[k][j].action?.resolution == nil { threads[k][j].action?.resolution = "Replaced" } }
        }
        var m = ChatMsg(mine: false, text: "")
        m.action = note
        if let i = threads[qi].lastIndex(where: { $0.live }) {
            m.action?.turn = threads[qi][i].req
            threads[qi].insert(m, at: i)
        } else { threads[qi].append(m) }
    }

    func perform(_ name: String, _ a: [String: Any]) -> (ok: Bool, text: String) {
        guard live else { return (false, "Rejected: this question is no longer waiting for an answer.") }
        switch name {
        case "get_state": return (true, stateText())
        case "open_tab": return openTab(a)
        case "propose": return propose(a)
        case "close_send_back":
            withAnimation(Motion.quick) { sendBackOpen = false }
            return (true, "Applied.")
        case "undo_last": return undoLast()
        case "remember_rule": return proposeRule(a)
        default: break
        }
        guard let qi = questionArg(a) else { return (false, "Rejected: no such question. Use q between 1 and \(q.count).") }
        let before = q[qi]
        let opts = request.questions[qi].options
        let multi = request.questions[qi].multiSelect ?? false
        switch name {
        case "select_options":
            let raw = lettersArg(a)
            let idx = raw.compactMap { optionIndex(qi, $0) }
            guard !raw.isEmpty, idx.count == raw.count else { return (false, "Rejected: unknown option. Q\(qi + 1) has options 1 to \(opts.count) and other.") }
            if !multi && idx.count > 1 { return (false, "Rejected: Q\(qi + 1) is single-select, so only one option can be picked.") }
            let mode = a["mode"] as? String ?? "replace"
            if multi {
                switch mode {
                case "add": q[qi].picked.formUnion(idx)
                case "remove": q[qi].picked.subtract(idx)
                default: q[qi].picked = Set(idx)
                }
            } else if mode == "remove" {
                q[qi].picked.subtract(idx)
            } else {
                q[qi].picked = Set(idx)
                q[qi].previewOpen = opts.indices.contains(idx[0]) && opts[idx[0]].preview != nil ? idx[0] : nil
            }
            record("Now \(answerText(qi).isEmpty ? "no answer" : "“" + clip(answerText(qi), 60) + "”") on Q\(qi + 1)", [(qi, before, q[qi])])
            let empty = q[qi].picked.contains(otherIndex(qi)) && q[qi].other.trimmingCharacters(in: .whitespaces).isEmpty
            return (true, "Applied. " + (empty ? "Something else is selected but its text is empty; call set_other. " : "") + stateText())
        case "set_other":
            guard let t = a["text"] as? String else { return (false, "Rejected: text is required.") }
            q[qi].other = t
            if t.trimmingCharacters(in: .whitespaces).isEmpty { q[qi].picked.remove(otherIndex(qi)) }
            else if multi { q[qi].picked.insert(otherIndex(qi)) } else { q[qi].picked = [otherIndex(qi)]; q[qi].previewOpen = nil }
            record("Wrote “\(clip(t, 60))” as Something else on Q\(qi + 1)", [(qi, before, q[qi])])
            return (true, "Applied. " + stateText())
        case "clear_answer":
            clear(qi)
            record("Cleared the answer on Q\(qi + 1)", [(qi, before, q[qi])])
            return (true, "Applied. " + stateText())
        case "set_note":
            let t = (a["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let mode = a["mode"] as? String ?? "replace"
            if mode != "clear" && t.isEmpty { return (false, "Rejected: the note text is empty. Use mode clear to remove the note.") }
            q[qi].drafting = false
            q[qi].draftQueued = false
            q[qi].noteBackup = q[qi].note
            switch mode {
            case "clear": q[qi].note = ""
            case "append": q[qi].note = q[qi].note.isEmpty ? t : q[qi].note + "\n" + t
            default: q[qi].note = t
            }
            q[qi].noteEdited = false
            q[qi].draftStatus = nil
            cueNote(qi, "Note updated for Q\(qi + 1)")
            record((mode == "clear" ? "Cleared the note on Q" : mode == "append" ? "Added to the note on Q" : "Wrote the note on Q") + "\(qi + 1)", [(qi, before, q[qi])])
            return (true, "Applied. " + stateText())
        case "toggle_preview":
            guard let l = lettersArg(["options": a["option"] ?? a["letter"] ?? ""]).first, let oi = optionIndex(qi, l), oi < opts.count, opts[oi].preview != nil else { return (false, "Rejected: that option has no preview.") }
            q[qi].previewOpen = (a["open"] as? Bool ?? (q[qi].previewOpen != oi)) ? oi : nil
            return (true, "Applied.")
        case "flag_send_back":
            if a["flagged"] as? Bool == false {
                q[qi].flagged = false
                record("Unflagged Q\(qi + 1)", [(qi, before, q[qi])])
                return (true, "Applied. " + stateText())
            }
            let r = (a["reason"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !r.isEmpty else { return (false, "Rejected: a reason is required.") }
            q[qi].flagged = true
            q[qi].reason = r
            record("Flagged Q\(qi + 1) to send back: “\(clip(r, 60))”", [(qi, before, q[qi])])
            return (true, "Applied. Nothing was sent; the user still has to open Send back and confirm.")
        default:
            return (false, "Rejected: unknown tool \(name).")
        }
    }

    private func openTab(_ a: [String: Any]) -> (ok: Bool, text: String) {
        let t = String(describing: a["target"] ?? "").lowercased()
        let before = tab
        if t == "review" { tab = q.count }
        else if let n = Int(t.trimmingCharacters(in: CharacterSet(charactersIn: "q "))), (1...q.count).contains(n) { tab = n - 1 }
        else { return (false, "Rejected: target must be a question number or \"review\".") }
        if before != tab { record("Switched to " + (tab < q.count ? "Q\(tab + 1)" : "Review"), tabBefore: before) }
        return (true, "Applied.")
    }

    private func propose(_ a: [String: Any]) -> (ok: Bool, text: String) {
        switch a["kind"] as? String {
        case "send_answers":
            var n = ActionNote(summary: "Send the answers to the agent?")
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
            let before = q[qi]
            q[qi].flagged = true
            if let r = a["reason"] as? String, !r.trimmingCharacters(in: .whitespaces).isEmpty { q[qi].reason = r }
            withAnimation(Motion.quick) { sendBackOpen = true }
            record("Opened Send back for Q\(qi + 1) with the reason “\(clip(q[qi].reason, 60))”", [(qi, before, q[qi])], closesSheet: true)
            return (true, "Opened the send-back sheet for the user to review and confirm. Nothing has been sent.")
        default:
            return (false, "Rejected: kind must be send_answers, send_back or dismiss.")
        }
    }

    private func undoLast() -> (ok: Bool, text: String) {
        for k in [min(lastChatQ, threads.count - 1)] {
            if let m = threads[k].last(where: { $0.action != nil && $0.action?.confirm == nil && $0.action?.undone == false }) {
                undoAction(k, m.id)
                return (true, "Undone. " + stateText())
            }
        }
        return (false, "Rejected: nothing to undo.")
    }

    private func restore<T: Equatable>(_ k: Int, _ kp: WritableKeyPath<QState, T>, _ c: (q: Int, before: QState, after: QState)) {
        if q[k][keyPath: kp] == c.after[keyPath: kp] { q[k][keyPath: kp] = c.before[keyPath: kp] }
    }

    /// Puts back only what the action changed and only where nothing has changed it since, so later edits survive an Undo.
    func undoAction(_ qi: Int, _ id: UUID) {
        guard let i = threads[qi].firstIndex(where: { $0.id == id }), var n = threads[qi][i].action, !n.undone, live else { return }
        for c in n.changes {
            restore(c.q, \.picked, c); restore(c.q, \.other, c); restore(c.q, \.note, c); restore(c.q, \.previewOpen, c)
            restore(c.q, \.flagged, c); restore(c.q, \.reason, c); restore(c.q, \.noteBackup, c)
        }
        if let t = n.tab { tab = t }
        if n.closesSheet { sendBackOpen = false }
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
        case .rule(let r): Rules.shared.add(r)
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
            Group {
                if n.confirm == nil { done(n) }
                else if n.resolution == nil && call.live { asking(n) }
                else { HStack(alignment: .firstTextBaseline, spacing: 8) { mark(n); words(n); Spacer(minLength: 8); Text(n.resolution ?? "").type(.meta).foregroundColor(T.muted) } }
            }
            .padding(.vertical, 2)
        }
    }

    func mark(_ n: ActionNote) -> some View {
        Image(systemName: n.confirm == nil ? "checkmark" : "questionmark.circle").font(.system(size: 13, weight: .medium))
            .foregroundColor(T.ai).frame(width: 16).accessibilityLabel(n.confirm == nil ? "Changed" : "Needs your yes")
    }

    func words(_ n: ActionNote) -> some View {
        Text(n.confirm == .sendAnswers ? "Send \(call.answeredCount) of \(call.q.count) answers to the agent?" : n.summary)
            .type(.small).foregroundColor(n.undone ? T.muted : T.ink).strikethrough(n.undone).fixedSize(horizontal: false, vertical: true)
    }

    func done(_ n: ActionNote) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            mark(n)
            words(n)
            Spacer(minLength: 8)
            if n.undone {
                Text("Undone").type(.meta).foregroundColor(T.muted)
            } else if call.live {
                LinkButton(title: "Undo") { animate { call.undoAction(i, msg.id) } }.fixedSize()
                let rows = call.turnUndoCount(i, msg.id)
                if rows > 1 { LinkButton(title: "Undo all \(rows)") { animate { call.undoTurn(i, msg.id) } }.fixedSize() }
            }
        }
    }

    func asking(_ n: ActionNote) -> some View {
        let buttons = HStack(spacing: 8) {
            TextButton(title: "Cancel") { animate { call.resolveAction(i, msg.id, accept: false) } }
            PrimaryButton(title: n.confirm == .dismiss ? "Dismiss" : n.confirm == .sendAnswers ? "Send" : "Remember") { call.resolveAction(i, msg.id, accept: true) }
        }.fixedSize()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { mark(n); words(n).fixedSize(); Spacer(minLength: 8); buttons }
            VStack(alignment: .trailing, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) { mark(n); words(n); Spacer(minLength: 0) }
                buttons
            }
        }
    }
}
