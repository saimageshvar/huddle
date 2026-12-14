import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
    case general = "General", rules = "My rules", labs = "Labs"
    var id: String { rawValue }
    var icon: String { self == .general ? "gearshape" : self == .rules ? "list.bullet.rectangle" : "flask" }
}

final class SettingsState: ObservableObject {
    static let shared = SettingsState()
    @Published var section = SettingsSection.general
    @Published var model = Prefs.model { didSet { Prefs.model = model } }
    @Published var effort = Prefs.effort { didSet { Prefs.effort = effort } }
    @Published var labQuery = ""
    @Published var editorURL = EvidenceLinks.template { didSet { EvidenceLinks.template = editorURL } }
}

struct SettingsView: View {
    @ObservedObject var state = SettingsState.shared

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(SettingsSection.allCases) { s in
                    Button { state.section = s } label: {
                        HStack(spacing: 8) { Image(systemName: s.icon).frame(width: 18); Text(s.rawValue); Spacer() }
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .foregroundColor(state.section == s ? T.inkText : T.ink)
                            .background(RoundedRectangle(cornerRadius: 8).fill(state.section == s ? T.accent : Color.clear))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).pointer()
                }
                Spacer()
            }.padding(12).frame(width: 180).background(T.faint)
            Divider()
            ScrollView {
                Group {
                    switch state.section {
                    case .general: GeneralSettings()
                    case .rules: RulesSettings()
                    case .labs: LabsSettings()
                    }
                }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minWidth: 760, minHeight: 520)
        .background(T.page)
    }
}

struct GeneralSettings: View {
    @ObservedObject var state = SettingsState.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("General").font(.title2.weight(.semibold))
            VStack(alignment: .leading, spacing: 6) {
                Text("Assistant model").fontWeight(.semibold)
                Picker("", selection: $state.model) { ForEach(Prefs.models, id: \.id) { m in Text("\(m.name) · \(m.note)").tag(m.id) } }
                    .labelsHidden().frame(maxWidth: 360)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Effort").fontWeight(.semibold)
                Picker("", selection: $state.effort) { ForEach(Prefs.efforts, id: \.self) { Text($0.capitalized).tag($0) } }
                    .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 360)
            }
            Text("The chat's own picker changes the same setting.").font(.callout).foregroundColor(T.muted)
            VStack(alignment: .leading, spacing: 6) {
                Text("Editor link").fontWeight(.semibold)
                TextField("vscode://file{path}:{line}", text: $state.editorURL).textFieldStyle(.roundedBorder).frame(maxWidth: 360)
                Text("Used by Evidence links in Labs. {path} and {line} are filled in; for example cursor://file{path}:{line} or idea://open?file={path}&line={line}.")
                    .font(.callout).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct LabsSettings: View {
    @ObservedObject var labs = Labs.shared
    @ObservedObject var state = SettingsState.shared

    var shown: [Lab] {
        let q = state.labQuery.trimmingCharacters(in: .whitespaces).lowercased()
        return q.isEmpty ? Lab.allCases : Lab.allCases.filter { $0.title.lowercased().contains(q) || $0.blurb.lowercased().contains(q) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("Labs").font(.title2.weight(.semibold))
                Text("\(labs.enabled.count) of \(Lab.allCases.count) on").foregroundColor(T.muted)
                Spacer()
                TextField("Search", text: $state.labQuery).textFieldStyle(.roundedBorder).frame(width: 200)
                Button("Turn all off") { labs.allOff() }.disabled(labs.enabled.isEmpty)
            }
            Text("Experimental features for the side pane. Changes apply at once; ones that change the assistant's behaviour apply from your next chat message.")
                .foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), spacing: 14, alignment: .top)], spacing: 14) {
                ForEach(shown) { l in LabCard(lab: l, on: labs.binding(l)) }
            }
        }
    }
}

struct LabCard: View {
    let lab: Lab
    @Binding var on: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Text(lab.title).fontWeight(.semibold)
                Spacer()
                Toggle("", isOn: $on).toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            Text(lab.blurb).font(.callout).foregroundColor(T.muted).fixedSize(horizontal: false, vertical: true)
            if lab.usesTokens { Chip(text: "uses extra tokens") }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(on ? T.accent.opacity(0.07) : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? T.accent.opacity(0.6) : T.border, lineWidth: on ? 1.5 : 1))
        .animation(Motion.quick, value: on)
    }
}
