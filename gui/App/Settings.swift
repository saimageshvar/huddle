import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case general = "General", rules = "My rules", labs = "Labs"
    var id: String { rawValue }
    var icon: String { self == .general ? "gearshape" : self == .rules ? "checklist" : "flask" }
}

final class SettingsState: ObservableObject {
    static let shared = SettingsState()
    @Published var section = SettingsSection.general
    @Published var labQuery = ""
}

struct SettingsView: View {
    @ObservedObject var state = SettingsState.shared

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(SettingsSection.allCases) { s in SettingsTab(section: s, on: state.section == s) { state.section = s } }
                Spacer()
            }.padding(.horizontal, 8).padding(.vertical, 14).frame(width: 190).background(T.side)
            ScrollView {
                Group {
                    switch state.section {
                    case .general: GeneralSettings()
                    case .rules: RulesSettings()
                    case .labs: LabsSettings()
                    }
                }.padding(.horizontal, 34).padding(.vertical, 24).frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 760, minHeight: 520)
        .background(T.page).type(.body).foregroundColor(T.ink)
    }
}

struct SettingsTab: View {
    let section: SettingsSection
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) { Image(systemName: section.icon).frame(width: 16); Text(section.rawValue); Spacer() }
                .font(.system(size: 13, weight: .medium)).foregroundColor(on ? T.ink : T.muted)
                .padding(.horizontal, 9).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? T.fill : Color.clear))
                .contentShape(Rectangle()).hoverTint(6)
        }.buttonStyle(.plain).pointer().accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A name and a grey sentence on the left, the control on the right.
struct SettingRow<C: View>: View {
    let title: String
    let line: String
    @ViewBuilder var control: C
    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(line).type(.small).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
            control
        }.padding(.vertical, 10)
    }
}

struct GeneralSettings: View {
    @ObservedObject var prefs = PrefsObject.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("General").type(.page).padding(.bottom, 14)
            Text("Assistant").font(.system(size: 14, weight: .semibold)).padding(.bottom, 6)
            Hairline()
            SettingRow(title: "Assistant model", line: Prefs.models.first { $0.id == prefs.model }?.note ?? "") {
                Menu {
                    Picker("Assistant model", selection: $prefs.model) { ForEach(Prefs.models, id: \.id) { m in Text("\(m.name) · \(m.note)").tag(m.id) } }
                        .pickerStyle(.inline).labelsHidden()
                } label: {
                    HStack(spacing: 6) { Text(Prefs.modelName(prefs.model)).lineLimit(1); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundColor(T.muted) }
                        .font(.system(size: 13, weight: .medium)).foregroundColor(T.ink).padding(.horizontal, 12).frame(height: 32)
                        .background(RoundedRectangle(cornerRadius: 6).fill(T.fill)).contentShape(Rectangle())
                }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().pointer()
                    .accessibilityLabel("Assistant model").accessibilityValue(Prefs.modelName(prefs.model))
            }
            Hairline()
            SettingRow(title: "Effort", line: "How long it thinks before it replies.") {
                Segments(values: Prefs.efforts, title: { $0.capitalized }, selection: $prefs.effort).accessibilityElement(children: .contain).accessibilityLabel("Effort")
            }
            Text("The chat's own picker changes the same setting.").type(.meta).foregroundColor(T.muted).padding(.top, 14)
        }
    }
}

/// How the Labs list shows one lab: an icon and one short sentence. The full text is the lab's own blurb.
struct LabLine {
    let icon: String
    let text: String

    static let known: [String: LabLine] = [
        "Council": LabLine(icon: "person.2", text: "Three reviewers vote separately, with reasons."),
        "DecisionMatrix": LabLine(icon: "slider.horizontal.3", text: "Scores the options on what matters to you."),
        "MissingOption": LabLine(icon: "plus", text: "Looks for good answers the agent left out."),
        "HowSure": LabLine(icon: "gauge.medium", text: "Tells the agent how firm your answer is."),
        "DecisionMap": LabLine(icon: "arrow.triangle.branch", text: "Shows where each option leads, two steps ahead."),
        "PlainWords": LabLine(icon: "textformat", text: "Rewrites the question in everyday words."),
        "Snooze": LabLine(icon: "moon", text: "Puts a question aside for a while."),
        "FastRedraw": LabLine(icon: "bolt", text: "Keeps long chats smooth."),
        "intentChat": LabLine(icon: "wand.and.stars", text: "Picks and writes the note from what you say."),
        "pushback": LabLine(icon: "exclamationmark.triangle", text: "Warns when your answer goes against the chat or the code."),
        "arrivalBrief": LabLine(icon: "lightbulb", text: "Lists what the agent glossed over."),
        "chips": LabLine(icon: "hand.tap", text: "Ends each reply with likely next steps."),
        "ghostNote": LabLine(icon: "sparkle", text: "Offers a note after each reply."),
        "crossQuestion": LabLine(icon: "arrow.left.arrow.right", text: "Warns when two answers do not fit together."),
        "confidence": LabLine(icon: "chart.bar", text: "Shows how sure the assistant is, and the case against."),
        "checkClaim": LabLine(icon: "checkmark.seal", text: "Checks a claim in the code or the transcript."),
        "prefMemory": LabLine(icon: "bookmark", text: "Applies your standing rules to every question."),
        "compare": LabLine(icon: "tablecells", text: "Puts the options side by side in a table."),
        "storySoFar": LabLine(icon: "text.alignleft", text: "Sums up what led to this question."),
        "autoModel": LabLine(icon: "dial.low", text: "Picks the model by how hard the question is."),
        "slashPalette": LabLine(icon: "command", text: "Type / in the chat to see what it can do."),
    ]

    static func of(_ id: String, _ blurb: String) -> LabLine {
        known[id] ?? LabLine(icon: "flask", text: blurb.components(separatedBy: ". ").first.map { $0.hasSuffix(".") ? $0 : $0 + "." } ?? blurb)
    }
}

struct LabItem: Identifiable {
    let id: String
    let title: String
    let blurb: String
    let usesTokens: Bool
    let on: Binding<Bool>
}

struct LabsSettings: View {
    @ObservedObject var labs = Labs.shared
    @ObservedObject var state = SettingsState.shared

    var groups: [(name: String, items: [LabItem])] {
        func features(_ gs: [LabGroup]) -> [LabItem] {
            gs.flatMap { g in
                labFeatures.filter { $0.group == g }.map { LabItem(id: $0.id, title: $0.title, blurb: $0.blurb, usesTokens: $0.usesTokens, on: labs.binding($0)) }
                    .sorted { ($0.usesTokens ? 0 : 1, $0.title) < ($1.usesTokens ? 0 : 1, $1.title) }
            }
        }
        let all = [(LabGroup.decide.rawValue, features([.decide])), (LabGroup.understand.rawValue, features([.understand])), ("Inbox and speed", features([.inbox, .speed])),
                   ("Side chat", Lab.allCases.map { LabItem(id: $0.id, title: $0.title, blurb: $0.blurb, usesTokens: $0.usesTokens, on: labs.binding($0)) })]
        let q = state.labQuery.trimmingCharacters(in: .whitespaces).lowercased()
        return all.map { g in (g.0, g.1.filter { l in q.isEmpty || [l.title, l.blurb, LabLine.of(l.id, l.blurb).text].contains { $0.lowercased().contains(q) } }) }.filter { !$0.1.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Labs").type(.page)
                Text("\(labs.count) of \(labs.total) on").foregroundColor(T.muted).lineLimit(1).fixedSize()
                Spacer(minLength: 8)
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundColor(T.muted)
                    TextField("Search", text: $state.labQuery, prompt: Text("Search").foregroundColor(T.muted)).textFieldStyle(.plain).font(.system(size: 13))
                }.padding(.horizontal, 10).frame(width: 190, height: 30).background(RoundedRectangle(cornerRadius: 6).fill(T.fill))
                TextButton(title: "Turn all off") { labs.allOff() }.fixedSize().disabled(labs.count == 0).opacity(labs.count == 0 ? 0.45 : 1)
            }
            ForEach(groups, id: \.name) { g in
                Text(g.name).font(.system(size: 14, weight: .semibold)).frame(height: 20).padding(.top, 16).padding(.bottom, 6).accessibilityAddTraits(.isHeader)
                ForEach(g.items) { l in Hairline(); LabRow(lab: l) }
            }
            if groups.isEmpty { Text("No lab matches “\(state.labQuery)”.").foregroundColor(T.muted).padding(.top, 24) }
            Text("Experimental features. Changes apply at once; ones that change the assistant's behaviour apply from your next chat message.")
                .type(.meta).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true).padding(.top, 20)
        }
    }
}

/// One lab on one line; a click on its words opens the full description under them.
struct LabRow: View {
    let lab: LabItem
    @StateObject private var open: Flag

    init(lab: LabItem, open: Bool = false) { self.lab = lab; _open = StateObject(wrappedValue: Flag(open)) }

    var body: some View {
        let line = LabLine.of(lab.id, lab.blurb)
        HStack(alignment: .top, spacing: 12) {
            Button { animate { open.on.toggle() } } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: line.icon).font(.system(size: 13, weight: .medium)).foregroundColor(T.muted).frame(width: 16, height: 19)
                    Text(lab.title).font(.system(size: 13, weight: .medium)).lineSpacing(3).foregroundColor(T.ink)
                        .fixedSize(horizontal: false, vertical: true).frame(width: 148, alignment: .leading).padding(.vertical, 1.5)
                    Text(open.on ? lab.blurb : line.text).type(.small).foregroundColor(T.muted).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 1.5)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).pointer().help(lab.blurb)
                .accessibilityLabel("\(lab.title). \(lab.blurb)").accessibilityValue(open.on ? "open" : "closed")
            if lab.usesTokens { Tag(text: "Uses tokens", tint: .yellow).fixedSize().frame(height: 19) }
            Toggle(lab.title, isOn: lab.on).toggleStyle(SmallSwitch()).accessibilityLabel(lab.title).frame(height: 19)
        }.padding(.vertical, 10)
    }
}
