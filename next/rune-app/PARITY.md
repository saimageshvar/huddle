# Parity: Swift Huddle (gui/) vs Huddle Rune

Source: `gui/App/*.swift`, `gui/Shared/Wire.swift`, `gui/Hook/*`, `gui/README.md`, `git log -- gui` (35 commits, stages 1-3 plus
polish). Status: **same** (equivalent), **better** (Rune does more), **ported** (built in this round), **differs** (deliberate
design difference), **skipped** (with the reason).

| Feature | Swift | Rune | Status | Decision |
|---|---|---|---|---|
| Wire protocol (one JSON line in, one out; drop = cancelled; `answer`/`reframe`; skipped string) | yes | shared `huddle-core` | same | - |
| Inbox of several calls, countdown, short id, branch, repo | sidebar | rail (strip below 1000 pt), filter at 6+ calls, progress pill | better | - |
| Answer questions, single/multi, Something else, recommended chip | yes | yes (puck, springs) | same | - |
| Option previews (Markdown, diff, mockup in monospace) | inline, open per option, multi-select toggles preview on tap | beside pane (wide) or fixed dock (narrow) | differs | Dock follows hover/focus; no per-option toggle needed |
| Keyboard: digits, Up/Down, Space, Left/Right, `n` | yes (mainline keys) | yes | same | - |
| Space on the picked single choice clears it | yes | yes | ported | round 4 |
| Clear answer link | per question | chip (only when something is answered), Backspace, menu | ported | round 4 |
| Down past the last option goes to the note; Up from its first line returns | yes | yes | ported | this round |
| Tab flips between question pane and chat box | yes | Tab = next question; `/` and ⌘/ jump to chat | differs | Rune's chat is always open; `/` is one key, and Tab stepping questions is the same as the tab strip |
| Notes per question, "Draft from discussion", undo draft | yes (confirm before replacing an edited note) | yes, Undo draft chip; no confirm | differs | Undo replaces the confirm dialog |
| `/note text` in chat drafts a note | yes | yes (core) | same | - |
| Review page (answers, skipped warning, edit) | inline edit per row | rows jump to the question, Return sends | differs | Same outcome, fewer modes |
| Send back (reframe): reason per question, kept answers go along | sheet with tick + reason; button in header | modal form; one **Send back…** button in the header | same | round 3 |
| Footer: Next / Review / Send answers | ⌘↵ = next, send only on Review | ⌘↵ submits (5 s undo), Return on Review sends | differs | Undo grace makes a direct submit safe |
| Undo a send within 5 s | no | yes | better | - |
| Deadline handling (expire, read-only banner, Dismiss) | stays until dismissed | banner, files under Sent after 10 s, send within 7 s of deadline leaves at once | differs | Keeps the inbox clean |
| Agent stopped waiting (socket drop) | Cancelled, read-only, Dismiss | same banner and Dismiss | same | - |
| Side assistant (`claude -p` stream-json, tools Read/Grep/Glob, resume) | yes | shared core | same | - |
| Streaming Markdown (lists, tables, code), caret, tool activity | yes | yes | same | - |
| Stop, Retry with hint, quick replies, PICK -> Apply suggestion | yes | yes | same | - |
| Copy a reply, Add reply to note | per message | per message | ported | this round |
| Copy conversation | no | yes | better | - |
| Model and effort picker, "applies from your next message" | yes | yes + caption | ported | caption added |
| Prefs persistence (model, effort) | UserDefaults | `next-prefs.json` | same | - |
| Stale assistant processes reaped on start | `reapStale` | `huddle_core::agent::reap_stale` (orphans of pid 1 only) | ported | this round |
| Arrival: Glass sound, window raised | yes | yes (`afplay`, mute with `HUDDLE_NO_SOUND=1`), plus Dock bounce and badge | ported | this round |
| Menu bar item with waiting count and call list | yes | yes (`rune::Tray`: H mark, count, calls, Open, Quit) | ported | this round; menu shows names, not live countdowns |
| Dock icon menu listing waiting calls | no | yes | better | - |
| Window remembers size and place | no (centred each time) | yes (`next-window.json`, ignored if off-screen) | better | this round |
| Window hidden when nothing waits; close button hides, app lives in the menu bar | yes (accessory app) | no: Listening screen; close/⌘Q ask first when calls wait | skipped | Would let a closed window leave `--live` silently listening; revisit if wanted |
| Resizable divider, collapse strips, zoomed chat | yes | no: discussion always open at 30 % (280-400 pt) | skipped | Conflicts with the always-open adaptive layout chosen in Polish C |
| Pasted images (`[image: path]` in answers and notes), pasted-text chips | yes | no | skipped | Rune's clipboard API has text and HTML only, and core's answer text has no attachment path |
| Image/blown-up thumbnails in chat | yes | no | skipped | as above |
| Edit menu (cut/copy/paste/undo) | installed by hand | Rune text fields handle them | same | - |
| Themes, appearance | `HUDDLE_APPEARANCE` | 3 themes + JSON drop-ins | better | - |
| Keyboard cheat sheet | none | `?` sheet | better | - |
| Accessibility labels, roles, selected traits | yes | roles/labels everywhere; text fields unnamed in the macOS tree (Rune limit) | differs | Known gap in README |
| `huddle-gui setup/uninstall/status`, hook auto-start (`open -g`, `--quiet`), `calls/` pruning | yes | no | skipped | Rune reuses the Swift hook as is; it writes no call files |
| Single instance (probe the socket first) | yes | yes, plus a Retry screen | better | - |
| SIGPIPE ignored, socket 0600, quit releases hooks | yes | yes, SIGTERM path too | same | - |
| Window minimum size | 1000 x 560 | 720 x 480 | differs | Popup-size use |

Tests: `cargo test` covers each ported item (`down_past_the_last_option_enters_the_note_and_up_returns`,
`a_reply_can_be_copied_or_added_to_the_note`, `a_saved_frame_must_still_be_on_screen`). The menu bar item and window memory
were checked on the real binary with a temp `HUDDLE_HOME` (`shots/parity/menubar.png`: the "H 3" is Huddle Rune with three demo
calls, the plain "H" beside it is the running Swift app).
