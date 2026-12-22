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
        if Labs.on(.termLookup) { c.append(SlashCommand(name: "explain", help: "Explain a term from the question", takesText: true)) }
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
        case "explain":
            guard !arg.isEmpty else { flash = "Say what to explain, like /explain \(Terms.find(request.questions[qi]).first ?? "Redis")."; return true }
            done()
            sendChat(qi, "Explain \(arg)", body: "Explain \"\(arg)\" as used in this question in at most three sentences, by its title if it is a ticket or finding. Look it up in the transcript and code; say so if you cannot find it.")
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
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(cmds) { c in
                        Button {
                            if c.takesText { call.q[i].input = "/\(c.name) "; focusField("q\(i).chat") }
                            else { _ = call.runSlash(i, "/" + c.name) }
                        } label: {
                            HStack(spacing: 10) {
                                Text("/" + c.name).font(.callout.monospaced()).fontWeight(.semibold).frame(width: 96, alignment: .leading)
                                Text(c.help).font(.callout).foregroundColor(T.muted)
                                Spacer()
                            }.padding(.horizontal, 12).padding(.vertical, 6).contentShape(Rectangle())
                        }.buttonStyle(.plain).pointer().hoverTint(6)
                    }
                }
                .padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 10).fill(T.page))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(T.border))
                .padding(.horizontal, 12).padding(.top, 8)
                .transition(.opacity)
            }
        }
    }
}
