import SwiftUI

/// Where a lab can add something to the window.
enum LabSlot {
    case header(Store, CallModel), question(CallModel, Int), option(CallModel, Int, Int), tools(CallModel, Int), answers(CallModel, Int), footer(CallModel)
    case chatTools(CallModel, Int), chatTop(CallModel, Int), reply(CallModel, Int, ChatMsg)
    case review(CallModel), reviewRow(CallModel, Int)
    case inbox(Store), inboxRow(Store, CallModel), home(Store), overlay(Store), window(Store, CallModel)
}

enum LabGroup: String, CaseIterable {
    case decide = "Deciding", understand = "Understanding", send = "Sending", inbox = "Inbox", memory = "Memory", speed = "Speed"
}

/// A lab that lives in one file of App/Features. build.sh lists the files, so deleting a file removes its lab.
protocol LabFeature {
    var id: String { get }
    var title: String { get }
    var blurb: String { get }
    var group: LabGroup { get }
    var usesTokens: Bool { get }
    /// Records answered questions in ~/.huddle/decisions.jsonl while this lab is on.
    var usesDecisions: Bool { get }
    /// Added to the assistant's instructions while the lab is on.
    var prompt: String? { get }
    /// Holds with a lower number are asked first.
    var holdOrder: Int { get }
    func view(_ slot: LabSlot) -> AnyView?
    func arrived(_ store: Store, _ call: CallModel)
    /// The question was closed without an answer from here.
    func left(_ store: Store, _ call: CallModel)
    /// True keeps the response back; send it later with `release`.
    func holds(_ store: Store, _ call: CallModel, _ r: Response) -> Bool
    func amend(_ call: CallModel, _ r: Response) -> Response
    func sent(_ store: Store, _ call: CallModel, _ r: Response)
    func chatContext(_ call: CallModel, _ i: Int) -> String
    func key(_ app: AppDelegate, _ e: NSEvent) -> Bool
    func tick(_ store: Store)
    /// The app is about to close; the hooks are still listening.
    func quitting(_ store: Store)
    /// True leaves the window where it is when a question arrives or nags.
    func holdsRaise(_ app: AppDelegate) -> Bool
    /// True keeps a waiting question out of the count, the nag and the blinking icon.
    func silences(_ call: CallModel) -> Bool
    func order(_ calls: [CallModel]) -> [CallModel]
    func hidesRecommended(_ call: CallModel, _ i: Int) -> Bool
    func reword(_ call: CallModel, _ i: Int) -> Question?
    /// Parsed Markdown with its links, when a lab has it ready.
    func blocks(_ text: String, _ linkRoot: String?) -> [MDBlock]?
}

extension LabFeature {
    var id: String { String(describing: type(of: self)) }
    var usesTokens: Bool { false }
    var usesDecisions: Bool { false }
    var prompt: String? { nil }
    var holdOrder: Int { 50 }
    func view(_ slot: LabSlot) -> AnyView? { nil }
    func arrived(_ store: Store, _ call: CallModel) {}
    func left(_ store: Store, _ call: CallModel) {}
    func holds(_ store: Store, _ call: CallModel, _ r: Response) -> Bool { false }
    func amend(_ call: CallModel, _ r: Response) -> Response { r }
    func sent(_ store: Store, _ call: CallModel, _ r: Response) {}
    func chatContext(_ call: CallModel, _ i: Int) -> String { "" }
    func key(_ app: AppDelegate, _ e: NSEvent) -> Bool { false }
    func tick(_ store: Store) {}
    func quitting(_ store: Store) {}
    func holdsRaise(_ app: AppDelegate) -> Bool { false }
    func silences(_ call: CallModel) -> Bool { false }
    func order(_ calls: [CallModel]) -> [CallModel] { calls }
    func hidesRecommended(_ call: CallModel, _ i: Int) -> Bool { false }
    func reword(_ call: CallModel, _ i: Int) -> Question? { nil }
    func blocks(_ text: String, _ linkRoot: String?) -> [MDBlock]? { nil }

    static var on: Bool { Labs.shared.features.contains(String(describing: Self.self)) }
}

/// Everything the labs that are on add at one place in the window.
struct Slot: View {
    let slot: LabSlot
    /// Makes every redraw of the parent reach the labs; the slot alone looks unchanged because it holds the same objects.
    private let redraw = UUID()
    @ObservedObject var labs = Labs.shared
    init(_ slot: LabSlot) { self.slot = slot }
    var body: some View {
        let views = labs.active.compactMap { f in f.view(slot).map { (id: f.id, view: $0) } }
        ForEach(views, id: \.id) { $0.view }
    }
}

/// What one lab remembers about one call; made on first use and gone with the call.
protocol LabState: ObservableObject { init() }

extension CallModel {
    func lab<S: LabState>(_ t: S.Type) -> S {
        let k = ObjectIdentifier(t)
        if let s = labStates[k] as? S { return s }
        let s = S()
        labStates[k] = s
        return s
    }

    /// A background check with its cost counted; `done` is skipped once the question is closed.
    func labCheck(_ key: String, _ prompt: String, schema: [String: Any], reads: Bool = false, model: String = "haiku",
                  done: @escaping ([String: Any]?, String?) -> Void) {
        oneShots[key]?.cancel()
        let dir = (request.transcriptPath as NSString).deletingLastPathComponent
        var shot: OneShot?
        shot = OneShot.run(prompt, schema: schema, cwd: request.cwd, readDirs: reads ? [request.cwd, dir] : nil, model: model) { [weak self] out in
            guard let self, self.live, self.oneShots[key] === shot else { return }
            self.oneShots[key] = nil
            self.addCost(out.cost)
            withAnimation(Motion.quick) { done(out.data, out.data == nil ? out.error ?? "No answer came back." : nil) }
        }
        oneShots[key] = shot
        if shot == nil { done(nil, "Could not start the check. Is the claude command installed?") }
    }

    /// The question as shown, which a lab may have reworded; the original text always goes back to the agent.
    func shown(_ i: Int) -> Question { Labs.shared.active.lazy.compactMap { $0.reword(self, i) }.first ?? request.questions[i] }

    func shownLabel(_ i: Int, _ label: String) -> (String, Bool) {
        let (l, rec) = cleanLabel(label)
        return (l, rec && !Labs.shared.active.contains { $0.hidesRecommended(self, i) })
    }
}

extension Response {
    var fingerprint: String {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        return (try? e.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

extension Store {
    /// Sends a response a lab was holding; other labs may still hold it. An answer changed while it was held starts over.
    func release(_ f: any LabFeature, _ c: CallModel, _ r: Response) {
        let now = c.answerResponse()
        if r.kind == "answer", now.fingerprint != r.fingerprint { respond(c, now); return }
        c.cleared[f.id] = r.fingerprint
        respond(c, r)
    }

    func held(_ c: CallModel, _ r: Response) -> Bool {
        let print = r.fingerprint
        return Labs.shared.active.sorted { $0.holdOrder < $1.holdOrder }.contains { c.cleared[$0.id] != print && $0.holds(self, c, r) }
    }

    var ordered: [CallModel] { Labs.shared.active.reduce(calls) { $1.order($0) } }
}

extension CallModel {
    var silenced: Bool { Labs.shared.active.contains { $0.silences(self) } }
}

/// The bordered card most labs draw in.
struct LabCardBox<C: View>: View {
    var icon: String
    var title: String
    var tint: Color = T.accent
    var onClose: (() -> Void)? = nil
    @ViewBuilder var content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundColor(tint)
                Text(title).fontWeight(.semibold)
                Spacer(minLength: 4)
                if let c = onClose { Button(action: c) { Image(systemName: "xmark").font(.caption) }.buttonStyle(.plain).pointer().help("Close") }
            }.font(.callout)
            content
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(tint.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(tint.opacity(0.35)))
    }
}

struct LabButton: View {
    let title: String
    let icon: String
    var active = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) { Image(systemName: icon); Text(title) }.font(.callout)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .foregroundColor(active ? T.accent : T.ink)
                .background(RoundedRectangle(cornerRadius: 7).fill(active ? T.accent.opacity(0.12) : Color.clear))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(active ? T.accent.opacity(0.6) : T.border)).hoverTint(7).fixedSize()
        }.buttonStyle(.plain).pointer()
    }
}

struct BusyLine: View {
    let text: String
    var body: some View { HStack(spacing: 6) { ProgressView().controlSize(.small); Text(text).foregroundColor(T.muted) }.font(.callout) }
}
