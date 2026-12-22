import SwiftUI

/// Evidence links: file paths and file:line references in replies open in your editor.
enum EvidenceLinks {
    static var template: String {
        get { UserDefaults.standard.string(forKey: "editorURL") ?? "vscode://file{path}:{line}" }
        set { UserDefaults.standard.set(newValue, forKey: "editorURL") }
    }

    private static let pattern = try! NSRegularExpression(pattern: #"(?<![\w/.:-])((?:~|\.{0,2})?/?(?:[\w.-]+/)+[\w.-]+\.[A-Za-z0-9]{1,8}|[\w-]+\.(?:swift|go|rb|py|js|ts|tsx|jsx|md|json|ya?ml|erb|haml|css|scss|sql|sh|rake))(?::(\d+))?"#)

    /// The agent's directory, then the top of its repository, because replies often write paths from there.
    private static func bases(_ root: String) -> [String] {
        var u = URL(fileURLWithPath: root)
        while u.path != "/" {
            if FileManager.default.fileExists(atPath: u.appendingPathComponent(".git").path) { return u.path == root ? [root] : [root, u.path] }
            u.deleteLastPathComponent()
        }
        return [root]
    }

    static func url(_ path: String, _ line: String?, root: String) -> URL? {
        var p = path
        if p.hasPrefix("~") { p = NSHomeDirectory() + p.dropFirst() }
        else if !p.hasPrefix("/") {
            let rel = p
            p = bases(root).map { ($0 as NSString).appendingPathComponent(rel) }.first { FileManager.default.fileExists(atPath: $0) } ?? rel
        }
        p = (p as NSString).standardizingPath
        guard FileManager.default.fileExists(atPath: p) else { return nil }
        let s = template.replacingOccurrences(of: "{path}", with: p.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? p)
            .replacingOccurrences(of: "{line}", with: line ?? "1")
        return URL(string: s)
    }

    /// Only paths that exist under the agent's directory (or absolute) become links, so prose like "e.g." never does.
    static func linked(_ t: AttributedString, root: String) -> AttributedString {
        let s = String(t.characters)
        var out = t
        for m in pattern.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
            guard let pr = Range(m.range(at: 1), in: s), let whole = Range(m.range, in: s) else { continue }
            let line = Range(m.range(at: 2), in: s).map { String(s[$0]) }
            guard let u = url(String(s[pr]), line, root: root) else { continue }
            let a = s.distance(from: s.startIndex, to: whole.lowerBound), b = s.distance(from: s.startIndex, to: whole.upperBound)
            let r = out.characters.index(out.startIndex, offsetBy: a)..<out.characters.index(out.startIndex, offsetBy: b)
            out[r].link = u
            out[r].underlineStyle = .single
        }
        return out
    }
}
