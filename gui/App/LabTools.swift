import SwiftUI

/// Runs a local program off the main thread and returns what it printed, cut at `limit` bytes; nil when it could not run, failed or took too long.
func runLocal(_ exe: String, _ args: [String], cwd: String, limit: Int = 2_000_000, ok: Set<Int32> = [0], done: @escaping (String?) -> Void) {
    DispatchQueue.global(qos: .userInitiated).async {
        let out = runLocalNow(exe, args, cwd: cwd, limit: limit, ok: ok)
        DispatchQueue.main.async { done(out) }
    }
}

func runLocalNow(_ exe: String, _ args: [String], cwd: String, limit: Int = 2_000_000, ok: Set<Int32> = [0], timeout: Double = 20) -> String? {
    guard FileManager.default.fileExists(atPath: cwd) else { return nil }
    let p = Process()
    p.executableURL = URL(fileURLWithPath: exe)
    p.arguments = args
    p.currentDirectoryURL = URL(fileURLWithPath: cwd)
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    p.standardInput = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return nil }
    let late = DispatchWorkItem { p.terminate() }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: late)
    defer { late.cancel() }
    let h = pipe.fileHandleForReading
    var data = Data()
    var cut = false
    while true {
        let d = h.availableData
        if d.isEmpty { break }
        data.append(d)
        if data.count > limit { cut = true; p.terminate(); break }
    }
    p.waitUntilExit()
    return cut || p.terminationReason == .exit && ok.contains(p.terminationStatus) ? String(decoding: data.prefix(limit), as: UTF8.self) : nil
}

/// The newest events of a session's transcript, read from the end so a very long one stays cheap.
enum Transcript {
    static func tail(_ path: String, bytes: Int = 600_000) -> [[String: Any]] {
        guard let h = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? h.close() }
        let size = Int((try? h.seekToEnd()) ?? 0)
        try? h.seek(toOffset: UInt64(max(0, size - bytes)))
        var lines = String(decoding: h.readDataToEndOfFile(), as: UTF8.self).split(separator: "\n")
        if size > bytes, !lines.isEmpty { lines.removeFirst() }
        return lines.compactMap { (try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any] }
    }

    static func content(_ e: [String: Any]) -> [[String: Any]] {
        let c = (e["message"] as? [String: Any])?["content"]
        if let s = c as? String { return [["type": "text", "text": s]] }
        return c as? [[String: Any]] ?? []
    }

    static func date(_ e: [String: Any]) -> Date? {
        (e["timestamp"] as? String).flatMap { try? Date($0, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true)) }
    }
}

/// The row of lab buttons under the options; takes no room when no lab adds one.
struct LabToolRow: View {
    let call: CallModel
    let i: Int
    @ObservedObject var labs = Labs.shared
    var body: some View {
        if call.live, labs.active.contains(where: { $0.view(.tools(call, i)) != nil }) {
            FlowRow(spacing: 8) { Slot(.tools(call, i)) }
        }
    }
}

/// A header button that opens a panel under itself.
struct LabPopover<C: View>: View {
    let title: String
    let icon: String
    var help = ""
    var onOpen: () -> Void = {}
    @ViewBuilder var content: C
    @StateObject private var open = Flag()
    var body: some View {
        LabButton(title: title, icon: icon, active: open.on) { onOpen(); open.on = true }.help(help)
            .popover(isPresented: Binding(get: { open.on }, set: { open.on = $0 }), arrowEdge: .bottom) { content.background(T.page) }
    }
}

/// A question over the window that a lab asks before something is sent.
struct LabSheet<C: View>: View {
    let icon: String
    let title: String
    var tint: Color = T.note
    @ViewBuilder var content: C
    var body: some View {
        ZStack {
            Color.black.opacity(0.35).contentShape(Rectangle()).onTapGesture {}
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) { Image(systemName: icon).foregroundColor(tint); Text(title).font(.title3.bold()) }
                content
            }
            .padding(24).frame(width: 520)
            .background(RoundedRectangle(cornerRadius: 14).fill(T.page).shadow(color: .black.opacity(0.2), radius: 18, y: 8))
        }.transition(.opacity)
    }
}

extension CallModel {
    /// The answer as it would leave now, with what the labs add.
    func outgoing(_ r: Response) -> Response { Labs.shared.active.reduce(r) { $1.amend(self, $0) } }
}
