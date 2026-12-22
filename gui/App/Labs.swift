import SwiftUI

/// Experimental side-pane features, each behind its own switch in Settings › Labs. All start off.
enum Lab: String, CaseIterable, Identifiable {
    case intentChat, pushback, arrivalBrief, chips, followThrough, noteCheck, ghostNote, crossQuestion, confidence, checkClaim
    case prefMemory, compare, storySoFar, precedent, autoModel, optionBut, evidenceLinks, termLookup, slashPalette, bulkAnswers

    var id: String { rawValue }
    var key: String { "lab." + rawValue }

    var title: String {
        switch self {
        case .intentChat: return "Act on intent"
        case .pushback: return "Push back on my answer"
        case .arrivalBrief: return "You should know"
        case .chips: return "Suggested actions"
        case .followThrough: return "Follow-through watch"
        case .noteCheck: return "Note check before sending"
        case .ghostNote: return "Live suggested note"
        case .crossQuestion: return "Cross-question checks"
        case .confidence: return "Confidence and dissent"
        case .checkClaim: return "Verify a claim"
        case .prefMemory: return "Remember my rules"
        case .compare: return "Compare options"
        case .storySoFar: return "Story so far"
        case .precedent: return "Precedent"
        case .autoModel: return "Auto model and cost"
        case .optionBut: return "Option, but…"
        case .evidenceLinks: return "Evidence links"
        case .termLookup: return "Explain terms"
        case .slashPalette: return "Slash commands"
        case .bulkAnswers: return "Bulk answers"
        }
    }

    var blurb: String {
        switch self {
        case .intentChat: return "Say \"a, and tell it to keep the old API\" and the assistant picks and writes the note in one go, with one Undo for the turn."
        case .pushback: return "When you pick or write a note, a quick check warns you if it contradicts the discussion or the code, with a one-click fix."
        case .arrivalBrief: return "When a question opens, a short card lists what the agent glossed over and the hidden costs of each option."
        case .chips: return "Each reply ends with buttons for the likely next steps, like picking an option or adding a caveat to the note."
        case .followThrough: return "After you answer, Huddle watches the agent's next turns and flags it in the inbox if it goes against your answer."
        case .noteCheck: return "Opening Review checks your notes for vagueness or contradictions, with a rewrite you can apply."
        case .ghostNote: return "After each reply, a suggested note appears greyed out in the note box. Accept it with one click."
        case .crossQuestion: return "Warns when one answer conflicts with another question, or when you already answered it in a chat."
        case .confidence: return "Recommendations show the assistant's own confidence and the strongest case against them."
        case .checkClaim: return "A Verify button on options and replies sends the assistant to check the claim in the code, transcript or git."
        case .prefMemory: return "Keeps your standing rules (like \"classic is the reference\") and applies them to every question. New rules need your OK."
        case .compare: return "A Compare button asks for a side-by-side table of the options."
        case .storySoFar: return "A three-line header on what the agent was doing and what led to this question."
        case .precedent: return "Shows how you answered similar questions before. Runs locally, no model call."
        case .autoModel: return "Picks Haiku, Sonnet or Opus per question by how hard it looks, and shows what each chat cost."
        case .optionBut: return "A \"…but\" button on each option starts a Something else answer from it."
        case .evidenceLinks: return "File paths and file:line references in replies open in your editor."
        case .termLookup: return "Ticket ids and code terms in the question are underlined; click one for a short explanation."
        case .slashPalette: return "Type / in the chat to see what the assistant can do: pick, note, compare, verify and more."
        case .bulkAnswers: return "\"Take the recommended answer everywhere except Q2\" in one message, with one Undo."
        }
    }

    var usesTokens: Bool {
        switch self {
        case .pushback, .arrivalBrief, .followThrough, .noteCheck, .ghostNote, .storySoFar, .termLookup: return true
        default: return false
        }
    }

    /// Text added to the assistant's instructions while the flag is on; sent with the next chat message, because a resumed session keeps its original system prompt.
    var promptSection: String? {
        switch self {
        case .intentChat:
            return "- Act on intent: when a message implies changes in the app (\"a, and tell it to keep the old API\", \"go with your pick and note the caveat\"), make every change it implies with the huddle tools in this one turn (pick, Something else text, note), without asking first, then confirm in one short line. Keep the user's own words in notes. Ask only when the intent is truly ambiguous."
        case .chips:
            return "- Suggested actions: end every reply (after any PICK line, as the very last thing) with a fenced block that starts with ```huddle and holds JSON: {\"chips\": [...]} with up to 4 likely next steps for the user. Each chip is {\"label\": short button text, \"tool\": a huddle tool name, \"args\": its arguments} to act in the app (always include q), or {\"label\": ..., \"say\": a message to send you} for a follow-up question. Only offer what fits now; never propose send_answers or dismiss as a chip. The block is hidden from the user."
        case .ghostNote:
            return "- Suggested note: whenever the discussion produced anything worth passing to the main agent (a decision, a caveat, a constraint), end the reply with the `Note:` section (before PICK and any huddle block), written in the user's voice and covering everything worth passing on so far, not just this reply. The app offers it to the user as a suggested note."
        case .crossQuestion:
            return "- Cross-question checks: before you answer about one question, glance at the others in huddle_state. Say so briefly when an answer here conflicts with another question's answer, or when something the user said already answers another question (offer to fill it in)."
        case .confidence:
            return "- Confidence: whenever a reply recommends an option or a course of action, end it (after any PICK line, as the very last thing) with a fenced block that starts with ```huddle and holds JSON with \"confidence\": \"high\", \"medium\" or \"low\" (your honest estimate) and \"dissent\": the strongest argument against your recommendation in one sentence. Use one block for everything: add \"chips\" to the same JSON when suggested actions are on."
        case .bulkAnswers:
            return "- Bulk answers: when the user asks for answers across several questions at once (\"take your recommendations everywhere except Q2\", \"a for all of them\"), apply them all with the huddle tools in this one turn, passing q each time, then list what you set in one short line per question. The user gets one Undo for the whole turn."
        default: return nil
        }
    }
}

final class Labs: ObservableObject {
    static let shared = Labs()
    @Published private(set) var enabled: Set<Lab>
    @Published private(set) var features: Set<String> { didSet { active = labFeatures.filter { features.contains($0.id) } } }
    private(set) var active: [any LabFeature] = []

    private init() {
        enabled = Set(Lab.allCases.filter { UserDefaults.standard.bool(forKey: $0.key) })
        let on = labFeatures.filter { UserDefaults.standard.bool(forKey: "lab." + $0.id) }
        features = Set(on.map { $0.id })
        active = on
    }

    var count: Int { enabled.count + active.count }
    var total: Int { Lab.allCases.count + labFeatures.count }

    func set(_ f: any LabFeature, _ on: Bool) {
        UserDefaults.standard.set(on, forKey: "lab." + f.id)
        if on { features.insert(f.id) } else { features.remove(f.id) }
    }

    func binding(_ f: any LabFeature) -> Binding<Bool> { Binding(get: { self.features.contains(f.id) }, set: { self.set(f, $0) }) }

    static func on(_ l: Lab) -> Bool { shared.enabled.contains(l) }

    func set(_ l: Lab, _ on: Bool) {
        UserDefaults.standard.set(on, forKey: l.key)
        if on { enabled.insert(l) } else { enabled.remove(l) }
    }

    func allOff() {
        for l in enabled { set(l, false) }
        for f in active { set(f, false) }
    }

    func binding(_ l: Lab) -> Binding<Bool> { Binding(get: { self.enabled.contains(l) }, set: { self.set(l, $0) }) }

    /// The instructions of every flag that is on, as one block for the next chat message; empty when none adds any.
    var promptBlock: String {
        var parts = Lab.allCases.filter { enabled.contains($0) }.compactMap { $0.promptSection }
        parts += active.compactMap { $0.prompt }
        if enabled.contains(.prefMemory) {
            let rules = Rules.shared.list
            parts.append("- The user's standing rules. Apply them to every question; when an option matches or breaks one, say so (\"Matches your rule: …\"). When the user states a new lasting preference, offer to keep it with the huddle tool remember_rule (it asks the user first)." + (rules.isEmpty ? " No rules yet." : "\n" + rules.map { "  - " + $0 }.joined(separator: "\n")))
        }
        return parts.isEmpty ? "" : "<huddle_labs>\nThese replace any earlier huddle_labs block.\n" + parts.joined(separator: "\n") + "\n</huddle_labs>"
    }
}
