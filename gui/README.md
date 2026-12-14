# Huddle GUI (stage 1)

Native macOS front end for huddle. The Go TUI is untouched.

    ./gui/build.sh    # builds gui/Huddle.app: Huddle (the app) + huddle-hook (Foundation-only, starts in ~4 ms)

Use it: point the PreToolUse hook for AskUserQuestion at `gui/Huddle.app/Contents/MacOS/huddle-hook`,
then `echo gui > ~/.huddle/ui` (or `HUDDLE_UI=gui`). Any other value delegates to the Go hook
(`~/.local/bin/huddle hook`, override with `HUDDLE_TUI_BIN`).

Flow: hook -> `~/.huddle/gui.sock` (one JSON line, connection held open) -> inbox window -> one JSON
line back -> hook prints the decision. App not running: the hook starts it (`open -g`) and waits 2 s.
Socket drops (Quit, crash, agent Esc): the call falls back to the built-in dialog / shows Cancelled.

Stage 1: inbox, questions, previews (plain text), notes, review, send back, timers, menu bar.
Later: side-agent chat + model/effort pickers (stage 2); resize/zoom, pasted images, Markdown (stage 3).
No SwiftUI `@State` (the Command Line Tools lack the macro plugin): state lives in ObservableObjects.

## Settings and Labs

Settings (⌘, or the menu-bar menu) has General (assistant model and effort, editor link), My rules,
and Labs: 20 experimental side-pane features, each off until you switch it on. Nothing needs a
restart: interface flags apply at once, flags that change the assistant's behaviour reach it as a
`<huddle_labs>` block on your next chat message (a resumed session keeps its first system prompt),
and background ones start or stop with the switch.

Background checks (push back, you should know, story so far, note check, explain terms,
follow-through) run as one-shot `claude -p` calls outside the chat session: no MCP servers, no
saved session, structured output, Haiku unless noted. They never add to the chat's history.

| Lab | What it does | Model calls |
|---|---|---|
| Act on intent | One message can pick, write Something else and the note; one Undo for the turn | in chat |
| Push back on my answer | Checks a pick or note 3 s after it changes; warning + one-click fix | Haiku, per change |
| You should know | Easy-to-miss points when a question opens; short, low-stakes sets skip it (Check anyway) | Sonnet, once per call |
| Suggested actions | Buttons under the newest reply, from a hidden ```huddle block | in chat |
| Follow-through watch | Checks the agent's next turns against your answers; sidebar + menu-bar count | Haiku, up to 2 |
| Note check before sending | Vague or contradicting notes on Review, with a rewrite | Haiku, on Review |
| Live suggested note | The newest reply's Note: section, offered in grey | none extra |
| Cross-question checks | Conflicts between answers; tab warning | Haiku (shares push back) |
| Confidence and dissent | The assistant's own confidence and the case against | in chat |
| Verify a claim | Verify buttons on options and replies | in chat |
| Remember my rules | `~/.huddle/rules.md`; new rules need your click | in chat |
| Compare options | One Markdown table of the options | in chat |
| Story so far | Three lines pinned above the chat | shares You should know |
| Precedent | Similar past answers from `~/.huddle/precedents.jsonl` | none |
| Auto model and cost | Per-call model by difficulty; cost meter | none extra |
| Option, but… | Something else prefilled from an option | none |
| Evidence links | Existing file paths in replies open via the editor link | none |
| Explain terms | Chips for ids and code terms; popover explanation | Haiku, per click |
| Slash commands | `/` lists commands above the composer | none |
| Bulk answers | Answers across questions in one turn; Review fills Recommended | in chat |
