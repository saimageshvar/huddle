import SwiftUI

/// Hands the choice to the agent, with limits it has to stay inside.
struct YouDecide: LabFeature {
    let title = "You decide, within limits"
    let blurb = "For questions you do not care about: let the agent choose, but tick the limits it must keep (easy to undo, no new dependencies, stop if it costs data) and have it report what it picked."
    let group = LabGroup.decide

    func view(_ slot: LabSlot) -> AnyView? {
        guard case .tools(let c, let i) = slot else { return nil }
        return AnyView(DecideButton(call: c, i: i))
    }
}

final class DecideLimits: ObservableObject {
    static let choices = ["Keep it easy to undo.", "Add no new dependencies or services.", "Stay in the files you have already changed.", "Stop and ask if it would lose data or change what users see.", "Take the option with the least code."]
    static let key = "lab.YouDecide.limits"
    @Published var on: Set<Int> { didSet { UserDefaults.standard.set(on.sorted(), forKey: Self.key) } }
    @Published var extra = ""
    init() { on = Set((UserDefaults.standard.array(forKey: Self.key) as? [Int] ?? [0, 3]).filter { Self.choices.indices.contains($0) }) }

    var text: String {
        let limits = on.sorted().map { Self.choices[$0] } + [extra.trimmingCharacters(in: .whitespacesAndNewlines)].filter { !$0.isEmpty }
        return "You decide." + (limits.isEmpty ? "" : " Limits:\n" + limits.map { "- " + $0 }.joined(separator: "\n") + "\n") + (limits.isEmpty ? " " : "") + "Tell me in one line what you picked and why, then go on."
    }
}

struct DecideButton: View {
    let call: CallModel
    let i: Int
    @StateObject private var open = Flag()
    @StateObject private var limits = DecideLimits()
    var body: some View {
        LabButton(title: "You decide…", icon: "hand.point.up.left", active: open.on) { open.on = true }.help("Let the agent choose, within limits you set")
            .popover(isPresented: Binding(get: { open.on }, set: { open.on = $0 }), arrowEdge: .bottom) {
                DecidePanel(limits: limits) {
                    call.lastChatQ = i
                    open.on = false
                    animate { _ = call.perform("set_other", ["q": i + 1, "text": limits.text]) }
                }
            }
    }
}

struct DecidePanel: View {
    @ObservedObject var limits: DecideLimits
    let use: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("The agent chooses, as long as it keeps to:").fontWeight(.semibold)
            ForEach(DecideLimits.choices.indices, id: \.self) { k in
                Toggle(DecideLimits.choices[k], isOn: Binding(get: { limits.on.contains(k) }, set: { if $0 { limits.on.insert(k) } else { limits.on.remove(k) } })).toggleStyle(.checkbox)
            }
            TextField("Another limit", text: $limits.extra).textFieldStyle(.roundedBorder)
            HStack { Text("It reports what it picked.").font(.caption).foregroundColor(T.muted); Spacer(); PrimaryButton(title: "Use as my answer", action: use) }
        }.padding(16).frame(width: 420)
    }
}
