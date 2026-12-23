import SwiftUI

/// Slash commands: typing / in the chat lists what the assistant can do; commands for labs that are off are not offered.
struct SlashCommand: Identifiable {
    let name: String
    let help: String
    let takesText: Bool
    var id: String { name }
}

extension CallModel {
    func slashCommands(_ qi: Int) -> [SlashCommand] {
        var c = [SlashCommand(name: "note", help: "Draft a note saying…", takesText: true),
                 SlashCommand(name: "pick", help: "Pick options, like /pick 2", takesText: true),
                 SlashCommand(name: "advisor", help: "Ask the advisor for an opinion", takesText: false),
                 SlashCommand(name: "summarize", help: "Summarize the discussion so far", takesText: false)]
        if Labs.on(.compare) { c.append(SlashCommand(name: "compare", help: "Side-by-side table of the options", takesText: false)) }
        if Labs.on(.checkClaim) { c.append(SlashCommand(name: "verify", help: "Verify an option, like /verify 2, or the last reply", takesText: true)) }
        c += [SlashCommand(name: "send", help: "Send the answers (asks first)", takesText: false),
              SlashCommand(name: "back", help: "Send the question back with a reason", takesText: true)]
        return c
    }

    /// The commands a half-typed name could mean, as the list above the composer shows them.
    func slashMatches(_ qi: Int, _ typed: String) -> [SlashCommand] {
        guard typed.hasPrefix("/"), !typed.contains(" "), !typed.contains("\n") else { return [] }
        return slashCommands(qi).filter { $0.name.hasPrefix(typed.dropFirst().lowercased()) }
    }

    /// Runs a typed command; false leaves the text to go to the assistant as a normal message.
    func runSlash(_ qi: Int, _ raw: String) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Labs.on(.slashPalette), t.hasPrefix("/") else { return false }
        let name = String(t.dropFirst().prefix { !$0.isWhitespace }).lowercased()
        let arg = String(t.dropFirst(name.count + 1)).trimmingCharacters(in: .whitespaces)
        if !slashCommands(qi).contains(where: { $0.name == name }), !t.contains(where: { $0.isWhitespace }), let c = slashMatches(qi, t).first {
            if c.takesText { q[qi].input = "/\(c.name) "; return true }
            return runSlash(qi, "/" + c.name)
        }
        guard slashCommands(qi).contains(where: { $0.name == name }) else { return false }
        func done() { q[qi].input = "" }
        lastChatQ = qi
        if chatBusy, ["compare", "verify"].contains(name) { flash = "Wait for the reply to finish first."; return true }
        switch name {
        case "note": return false
        case "pick":
            let named = arg.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            let labels = request.questions[qi].options.map { cleanLabel($0.label).0.lowercased() }
            let picks = named.allSatisfy({ labels.contains($0.lowercased()) }) && !named.isEmpty ? named : arg.split { $0 == "," || $0 == " " }.map(String.init)
            let r = perform("select_options", ["q": qi + 1, "options": picks])
            if !r.ok { flash = r.text } else { done() }
        case "advisor": done(); askAdvisor(qi)
        case "summarize": done(); sendChat(qi, "Summarize the discussion so far", body: "Summarize our discussion about this question so far in a few bullet points: what was considered, what the user leans toward and why, and what is still open.")
        case "compare": done(); compareOptions(qi)
        case "verify":
            if let n = Int(arg) {
                guard request.questions[qi].options.indices.contains(n - 1) else { flash = "This question has options 1 to \(request.questions[qi].options.count)."; return true }
                done(); verifyOption(qi, n - 1)
            } else if let m = threads[qi].last(where: { !$0.mine && $0.action == nil && !$0.failed }) { done(); verifyReply(qi, splitPick(m.text, call: self).0) }
            else { flash = "Say which option to verify, like /verify 2." }
        case "send": done(); _ = perform("propose", ["kind": "send_answers"])
        case "back": done(); _ = perform("propose", ["kind": "send_back", "q": qi + 1, "reason": arg])
        default: return false
        }
        return true
    }
}

struct SlashPalette: View {
    @ObservedObject var call: CallModel
    @ObservedObject var labs = Labs.shared
    let i: Int
    var body: some View {
        let t = call.q[i].input
        if labs.enabled.contains(.slashPalette) {
            let cmds = call.slashMatches(i, t)
            if !cmds.isEmpty {
                // The lit row is the one Enter runs.
                let lit = (cmds.first { $0.name == t.dropFirst().lowercased() } ?? cmds[0]).name
                VStack(alignment: .leading, spacing: 0) {
                    Text("Commands").font(.system(size: 11, weight: .medium)).foregroundColor(T.muted).padding(.horizontal, 8).padding(.vertical, 4)
                    ViewThatFits(in: .vertical) {
                        rows(cmds, lit)
                        ScrollView { rows(cmds, lit) }
                    }
                }
                .padding(6)
                .frame(maxWidth: 360)
                .background(RoundedRectangle(cornerRadius: 10).fill(T.pop).floating())
                .transition(.opacity)
            }
        }
    }

    func rows(_ cmds: [SlashCommand], _ lit: String) -> some View {
        VStack(spacing: 0) {
            ForEach(cmds) { c in
                Button {
                    if c.takesText { call.q[i].input = "/\(c.name) "; focusField("q\(i).chat") }
                    else { _ = call.runSlash(i, "/" + c.name) }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("/" + c.name).font(.system(size: 13)).foregroundColor(T.ink).frame(width: 76, alignment: .leading)
                        Text(c.help).font(.system(size: 12)).foregroundColor(T.muted).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4).frame(minHeight: 30)
                    .background(RoundedRectangle(cornerRadius: 6).fill(c.name == lit ? T.fill : Color.clear))
                    .contentShape(Rectangle()).hoverTint(6)
                }.buttonStyle(.plain).pointer().accessibilityAddTraits(c.name == lit ? .isSelected : [])
            }
        }
    }
}
