import SwiftUI

/// Stops a pasted key or password from leaving in an answer or note, where it would stay in the transcript.
struct SecretGuard: LabFeature {
    let title = "Secret guard"
    let blurb = "Checks your answers and notes for keys, tokens and passwords before they go, and offers to take them out. A sent answer stays in the session's transcript on disk. Runs on your Mac."
    let group = LabGroup.send
    let holdOrder = 10

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .window(let s, let c) = slot else { return nil }
        return AnyView(SecretSheet(store: s, call: c, st: c.lab(Secrets.self), feature: self))
    }

    func holds(_ store: Store, _ call: CallModel, _ r: Response) -> Bool {
        let found = Secrets.find(call, r)
        guard !found.isEmpty else { return false }
        withAnimation(Motion.quick) { call.lab(Secrets.self).ask = (r, found) }
        return true
    }

    /// Esc closes the sheet; the answering keys wait until it is gone.
    func key(_ app: AppDelegate, _ e: NSEvent) -> Bool {
        guard e.window === app.window, let st = app.store.current?.lab(Secrets.self), st.ask != nil, !e.modifierFlags.contains(.command) || e.keyCode == 36 else { return false }
        if e.keyCode == 53 { animate { st.ask = nil } }
        return true
    }
}

final class Secrets: LabState {
    @Published var ask: (response: Response, found: [(kind: String, text: String)])?

    private static let patterns: [(String, NSRegularExpression)] = [
        ("Private key", #"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(?:-----END [A-Z ]*PRIVATE KEY-----|$)"#),
        ("AWS access key", #"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"#),
        ("GitHub token", #"\b(?:gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,})\b"#),
        ("Anthropic key", #"\bsk-ant-[A-Za-z0-9_-]{20,}"#),
        ("API key", #"\b(?:sk|pk|rk)[-_](?:live|test|proj)?[-_]?[A-Za-z0-9]{24,}\b"#),
        ("Google key", #"\bAIza[0-9A-Za-z_-]{35}\b"#),
        ("Slack token", #"\bxox[abprs]-[A-Za-z0-9-]{10,}"#),
        ("Signed token", #"\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}"#),
        ("Password in a link", #"(?<=://)[^\s/:@]+:[^\s/@]+(?=@)"#),
        ("Password", #"(?i)(?<=\b(?:password|passwd|secret|api[_-]key|token)\s?[=:]\s?)["']?(?=[^\s"']*\d)[^\s"',;]{8,}["']?"#),
    ].map { ($0.0, try! NSRegularExpression(pattern: $0.1)) }

    static func find(_ s: String) -> [(kind: String, text: String)] {
        var taken: [NSRange] = []
        var out: [(String, String)] = []
        for (kind, p) in patterns {
            for m in p.matches(in: s, range: NSRange(s.startIndex..., in: s)) where !taken.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) {
                guard let r = Range(m.range, in: s) else { continue }
                taken.append(m.range)
                let t = String(s[r])
                if !out.contains(where: { $0.1 == t }) { out.append((kind, t)) }
            }
        }
        return out
    }

    /// Only what the user wrote and is about to send, box by box, so whatever is found can also be taken out.
    static func find(_ c: CallModel, _ r: Response) -> [(kind: String, text: String)] {
        guard r.kind != "dismiss" else { return [] }
        var out: [(kind: String, text: String)] = []
        for i in c.q.indices {
            let other = c.q[i].picked.contains(c.otherIndex(i)) ? c.q[i].other : ""
            for f in [other] + (r.kind == "answer" ? [c.q[i].note] : c.q[i].flagged ? [c.q[i].reason] : []) {
                for x in find(f) where !out.contains(where: { $0.text == x.text }) { out.append(x) }
            }
        }
        return out
    }

    static func mask(_ s: String) -> String { s.count <= 8 ? String(repeating: "•", count: s.count) : "\(s.prefix(4))••••\(s.suffix(2))" }

    static func remove(_ c: CallModel, _ found: [(kind: String, text: String)]) {
        for f in found {
            for i in c.q.indices {
                c.q[i].other = c.q[i].other.replacingOccurrences(of: f.text, with: "[\(f.kind.lowercased()) removed]")
                c.q[i].note = c.q[i].note.replacingOccurrences(of: f.text, with: "[\(f.kind.lowercased()) removed]")
                c.q[i].reason = c.q[i].reason.replacingOccurrences(of: f.text, with: "[\(f.kind.lowercased()) removed]")
            }
        }
    }
}

struct SecretSheet: View {
    let store: Store
    let call: CallModel
    @ObservedObject var st: Secrets
    let feature: SecretGuard
    var body: some View {
        if let a = st.ask {
            LabSheet(icon: "key.slash", title: "This looks like a secret") {
                ForEach(Array(a.found.enumerated()), id: \.offset) { _, f in
                    HStack { Text(f.kind).fontWeight(.medium); Text(Secrets.mask(f.text)).font(.callout.monospaced()).foregroundColor(T.muted) }
                }
                Text("What you send is kept in the session's transcript.").foregroundColor(T.muted)
                HStack(spacing: 10) {
                    OutlineButton(title: "Go back") { animate { st.ask = nil } }
                    Spacer()
                    OutlineButton(title: "Send anyway") { animate { st.ask = nil }; store.release(feature, call, a.response) }
                    PrimaryButton(title: "Take it out and send") {
                        animate { st.ask = nil }
                        Secrets.remove(call, a.found)
                        if let r = a.response.kind == "reframe" ? call.sendBackResponse() : call.answerResponse() { store.respond(call, r) }
                    }
                }
            }
        }
    }
}
