import SwiftUI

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

extension CallModel {
    /// The answer as it would leave now, with what the labs add.
    func outgoing(_ r: Response) -> Response { Labs.shared.active.reduce(r) { $1.amend(self, $0) } }
}

extension Response {
    /// Adds a line under whatever note the question already has.
    mutating func addNote(_ line: String, to question: String) {
        var a = annotations?[question] ?? [:]
        a["notes"] = [a["notes"], line].compactMap { $0 }.joined(separator: "\n")
        annotations = (annotations ?? [:]).merging([question: a]) { $1 }
    }
}
