import SwiftUI

/// Where a lab can add something to the window.
enum LabSlot {
    case header(Store, CallModel), question(CallModel, Int), option(CallModel, Int, Int), tools(CallModel, Int)
    case inboxRow(Store, CallModel)
    /// Inside the note field, at its right end.
    case note(CallModel, Int)
    /// The lab's result, drawn by Peek.swift beside the question or in the middle.
    case peek(CallModel, Int)
}

enum LabGroup: String, CaseIterable {
    case decide = "Deciding", understand = "Understanding", inbox = "Inbox", speed = "Speed"
}

/// A lab that lives in one file of App/Features. build.sh lists the files, so deleting a file removes its lab.
protocol LabFeature {
    var id: String { get }
    var title: String { get }
    /// The heading of its centre peek.
    var peekTitle: String { get }
    var blurb: String { get }
    var group: LabGroup { get }
    var usesTokens: Bool { get }
    /// Lower comes first where labs stand in a row; equal ones keep the order of their names.
    var rank: Int { get }
    func view(_ slot: LabSlot) -> AnyView?
    func amend(_ call: CallModel, _ r: Response) -> Response
    func chatContext(_ call: CallModel, _ i: Int) -> String
    func tick(_ store: Store)
    /// True keeps a waiting question out of the count, the nag and the blinking icon.
    func silences(_ call: CallModel) -> Bool
    func order(_ calls: [CallModel]) -> [CallModel]
    func reword(_ call: CallModel, _ i: Int) -> Question?
    /// Parsed Markdown with its links, when a lab has it ready.
    func blocks(_ text: String) -> [MDBlock]?
}

extension LabFeature {
    var id: String { String(describing: type(of: self)) }
    var usesTokens: Bool { false }
    var rank: Int { 0 }
    var peekTitle: String { title }
    func view(_ slot: LabSlot) -> AnyView? { nil }
    func amend(_ call: CallModel, _ r: Response) -> Response { r }
    func chatContext(_ call: CallModel, _ i: Int) -> String { "" }
    func tick(_ store: Store) {}
    func silences(_ call: CallModel) -> Bool { false }
    func order(_ calls: [CallModel]) -> [CallModel] { calls }
    func reword(_ call: CallModel, _ i: Int) -> Question? { nil }
    func blocks(_ text: String) -> [MDBlock]? { nil }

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
        let views = labs.active.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }
            .compactMap { f in f.element.view(slot).map { (id: f.element.id, view: $0) } }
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
}

extension Store {
    var ordered: [CallModel] { Labs.shared.active.reduce(calls) { $1.order($0) } }
}

extension CallModel {
    var silenced: Bool { Labs.shared.active.contains { $0.silences(self) } }
}

/// The button a lab adds to a row.
struct LabButton: View {
    let title: String
    let icon: String
    var active = false
    let action: () -> Void
    var body: some View { ToolButton(title: title, icon: icon, active: active, action: action) }
}

struct BusyLine: View {
    let text: String
    var body: some View { HStack(spacing: 6) { ProgressView().controlSize(.small); Text(text).foregroundColor(T.muted) }.type(.small) }
}
