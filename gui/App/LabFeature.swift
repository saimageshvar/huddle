import SwiftUI

/// Where a lab can add something to the window.
enum LabSlot {
    case header(Store, CallModel), question(CallModel, Int), option(CallModel, Int, Int), tools(CallModel, Int), answers(CallModel, Int)
    case inboxRow(Store, CallModel)
}

enum LabGroup: String, CaseIterable {
    case decide = "Deciding", understand = "Understanding", inbox = "Inbox", speed = "Speed"
}

/// A lab that lives in one file of App/Features. build.sh lists the files, so deleting a file removes its lab.
protocol LabFeature {
    var id: String { get }
    var title: String { get }
    var blurb: String { get }
    var group: LabGroup { get }
    var usesTokens: Bool { get }
    func view(_ slot: LabSlot) -> AnyView?
    func amend(_ call: CallModel, _ r: Response) -> Response
    func chatContext(_ call: CallModel, _ i: Int) -> String
    func tick(_ store: Store)
    /// True keeps a waiting question out of the count, the nag and the blinking icon.
    func silences(_ call: CallModel) -> Bool
    func order(_ calls: [CallModel]) -> [CallModel]
    func reword(_ call: CallModel, _ i: Int) -> Question?
    /// Parsed Markdown with its links, when a lab has it ready.
    func blocks(_ text: String, _ linkRoot: String?) -> [MDBlock]?
}

extension LabFeature {
    var id: String { String(describing: type(of: self)) }
    var usesTokens: Bool { false }
    func view(_ slot: LabSlot) -> AnyView? { nil }
    func amend(_ call: CallModel, _ r: Response) -> Response { r }
    func chatContext(_ call: CallModel, _ i: Int) -> String { "" }
    func tick(_ store: Store) {}
    func silences(_ call: CallModel) -> Bool { false }
    func order(_ calls: [CallModel]) -> [CallModel] { calls }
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
}

extension Store {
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
