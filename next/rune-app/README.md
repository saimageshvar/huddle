# Huddle Rune

Huddle rebuilt in [Rune](https://github.com/anomalyco/rune) (pinned at `45e2375`). Each question
a Claude Code agent asks with `AskUserQuestion` arrives as a sheet of paper on a warm desk. You
pick, discuss, add a note and submit, and the sheet folds itself into a "Sent" pill.

The signature is springy, physical motion:

- **Selection puck.** In a single-select question the violet highlight flies from card to card on
  a spring (`El::matched` in place). Checkmarks pop in, and multi-select cards fill up one at a time.
- **Fold to send, unfold to undo.** On Submit or Send back, the sheet's surface flies and
  squashes into a "Sending" pill with a draining ring. For 5 s, **Undo** (⌘Z) flies the pill back
  out into the sheet with everything intact; then the reply leaves and the pill says "Sent".
- **Bloom on arrival.** On the idle screen the violet listening dot is matched to the next call,
  so the first question grows out of it.
- **Frosted bar.** The answer bar blurs the options as they scroll under it (`backdrop_blur`).
- Smaller touches: the question stepper and inbox selection slide (also matched), the preview
  cross-fades with a blur, "Suggested" tags breathe, and streaming replies show a caret.

## 60-second try-it

```sh
cd next/rune-app
./run.sh                     # builds, bundles dist/Huddle Rune.app, opens it with 3 sample calls
../core/target/release/huddle-send --socket ~/.huddle/next-rune.sock 2   # inject another call; prints the JSON reply
```

Then, in the window:

1. Press `1`–`9` to pick an option (`o` picks Something else and focuses its field), or click a card.
2. Press `→` or `Tab` to move to the next question, `⌘1`–`⌘9` to jump between calls in the inbox.
3. The discussion is always open on the right. Press `/` to jump to its box and ask the side assistant (`claude -p`). If its reply ends with
   a pick, you get an **Apply suggestion** button and the option is tagged **Suggested**.
4. Press `n` for a note. **Draft from discussion** asks the assistant to write it.
5. With several questions, `→` past the last one opens **Review**: every answer, note and
   send-back reason on one page.
6. Press `⌘↵` to submit or `⌘⇧↵` to send back (it asks for a reason first). `⌘Z` within 5 s undoes.
7. Press `?` for the keyboard cheat sheet.

`HUDDLE_FAKE_AGENT=1 ./run.sh` uses a canned, streamed assistant instead of the real `claude`.

## Run modes

| Command | Socket | Notes |
|---|---|---|
| `./run.sh` (demo) | `$HUDDLE_HOME/next-rune.sock` | Preloads the three fixtures from huddle-core |
| `./run.sh --live` | `$HUDDLE_HOME/gui.sock` | What the existing Swift `huddle-hook` dials. Refuses to start while another app (the Swift Huddle) answers there |
| `target/release/huddle-rune --snap out.png --scene NAME [--look "Dark"]` | none | Headless render. `--list-scenes` lists the scenes |
| `target/release/huddle-rune --scene one --script scripts/pick-submit.json --strip s.png --frames 48 --every 4` | none | Headless animation strip |

`HUDDLE_HOME` defaults to `~/.huddle`. Model and effort for the assistant persist in
`$HUDDLE_HOME/next-prefs.json`.

Scenes: `blocked`, `quit`, `idle`, `one`, `picked`, `multi`, `chat`, `tool`, `note`, `other`, `review`, `back`,
`cancelled`, `toast`, `undo`, `help`, `ledger`, `arrive`, `icon`.

## Themes

The default theme is **Paper Blue**: white surfaces, a bright blue accent (`#2563EB`) and crisp neutral greys. Also built in:
**Paper Orange** and **Dark**. Switch with the palette button in the title bar, the **Theme** menu (`⌘⇧T` is Next
Theme) or `--look "Paper Orange"` for one run; the choice is saved as `theme` in `$HUDDLE_HOME/next-prefs.json`.

Add your own with no recompile: put a JSON file in `$HUDDLE_HOME/next-themes/` (`~/.huddle/next-themes/`) and
restart. A file whose `name` matches a built-in replaces it; a broken file is skipped with a note in the theme
picker and on stderr. `themes/*.json` in this folder are the built-ins, and a good starting point.

```json
{
  "name": "Mint",            // required, shown in the picker
  "dark": false,             // true for a dark theme (tunes shadows and a few tints)
  "bg": "#FFFFFF",           // required: the window behind the sheet
  "card": "#FFFFFF",         // required: the sheet, option cards, composer
  "ink": "#0F172A",          // required: primary text
  "accent": "#0A7A5A",       // required: selection, primary buttons, focus ring
  "rail": "#F6F8FB",         // inbox rail and discussion pane (default: bg)
  "sunk": "#F3F5F9",         // preview panes, code, inset panels
  "line": "#D5DBE5",         // borders of controls
  "line_soft": "#E6EAF0",    // hairlines and card borders
  "ink2": "#475569",         // secondary text
  "ink3": "#5B6B80",         // tertiary text, captions
  "accent_ink": "#065F46",   // accent used as text on a light tint
  "accent_soft": "#0A7A5A1A",// tint behind a selected option
  "on_accent": "#FFFFFF",    // text on an accent fill
  "green": "#15803D", "amber": "#92400E", "red": "#C81E1E",
  "shadow": "#0F172A24"
}
```

The `//` comments are for reading only (JSON has none). Only the first six keys are required; the rest are derived from them. Colours are `#rgb`, `#rrggbb`, `#rrggbbaa` or
`oklch(L C H)` / `oklch(L C H / A)`. Keep text at 4.5:1 or better on the surfaces it sits on (`cargo test` checks
the built-ins that way: ink, ink2, ink3 on bg, rail, card and sunk; accent, status colours and on_accent on theirs).

## Going live and back

1. Quit the Swift Huddle app (menu bar, Quit). The hook keeps working: it dials `~/.huddle/gui.sock`.
2. `./run.sh --live`. Questions from every Claude Code session now land in Huddle Rune.
3. To go back, quit Huddle Rune (`⌘Q`) and start the Swift Huddle again. Nothing else changes:
   the hook, `~/.claude/settings.json` and the Swift app are untouched.

While neither app runs, the hook falls back to Claude Code's own question dialog.

- **The Swift app still owns the socket.** Huddle Rune does not steal it. It opens with a "Not listening yet"
  screen that says which socket is taken, and a **Retry** button: quit the Swift app, press Retry, and it starts
  listening without a relaunch. (The same text goes to stderr.)
- **Quitting** (`⌘Q`, the Dock, the close button) with questions still waiting asks first. "Quit anyway" drops
  them: each hook's connection closes at once, so the agent falls back to Claude Code's own dialog and nothing
  hangs. A send in its undo window goes out first.
- **SIGTERM, SIGINT, SIGHUP** take the same path as a quit, so the socket file is removed and no hook is left
  waiting. Only a socket this app bound is removed, never another app's. A `kill -9` still leaves the file; the
  next start (of either app) replaces a stale one.

## Keyboard

| Key | Does |
|---|---|
| `1`–`9` | Pick an option (the last number is Something else); on Review, open that question |
| `↑` `↓` | Move the preview focus · `Space` / `↵` picks it (on Review, `↵` sends) |
| `←` `→` `Tab` | Previous or next question |
| `↓` past Something else | Into the note (↑ on its first line comes back) |
| `⌫` | Clear this question's answer (also Space on the picked single choice, as in the Swift app) |
| `o` `n` `/` | Something else · note · jump to the discussion box |
| `⌘↵` / `⌘⇧↵` | Submit / send back (also from inside text fields); the header's **Send back…** button opens the same form |
| `⌘1`–`⌘9`, `⌘[` `⌘]` | Jump to a call, previous / next call |
| `⌘Z` | Undo a send during its 5 s grace |
| `⌘⇧T` | Next theme |
| `?` | Keyboard cheat sheet |
| `Esc` | Close the send-back form or quit sheet; else leave a text field, then close the open drawer |

Bare keys are dead while a text field has focus. The **Call** and **View** menus list the same
actions with their shortcuts.

## Tests

`cargo test`: 33 tests, plus one ignored that drives the real `claude -p`. `cd ../core && cargo test` covers the shared logic.


`cargo test` drives the real view headlessly: a request over a real Unix socket is answered by
keyboard and by mouse (with a note), the reply JSON is checked, a dropped hook shows "The agent
stopped waiting", ⌘Z undoes a send inside its grace period, send back requires a reason, the
arrows walk the questions into the review page, and a fake-agent chat streams a reply whose PICK
becomes Apply suggestion. `cargo test -- --ignored real_claude` does the same against the real
`claude -p`.

## Also in the box

- Inbox rail for several sessions (progress pill, unread dot, scrolls), with a **Sent** footer;
  sent calls unfold to show exactly what went out per question (also on the idle screen).
- Discussion: streaming Markdown with a caret, tool activity, Stop (keeps any suggestion),
  error + Retry with a hint, quick replies, copy conversation, "discussed" marks on questions.
- Countdown ring drains over the hour; amber under 10 min; expired calls show a banner, then
  file themselves under Sent.
- Menu bar item (H mark, waiting count, a menu of the waiting calls), arrival sound (Glass; `HUDDLE_NO_SOUND=1` mutes), window size and place remembered in `next-window.json`. See `PARITY.md` for the full Swift comparison.
- Arrival signal: Dock badge with the waiting count, one bounce, window raised without taking
  key focus. The Dock icon's menu lists the waiting calls; pick one to open it.
- Idle CPU ≈ 1 % with nine waiting calls (`ambient_fps(24)`, no endless loops).
- Width-aware: the discussion (280–400 pt, 30 % of the window) is always open; the inbox rail shrinks to a
  strip below 1000 pt; the preview sits beside the options once the sheet is 720 pt, otherwise it lives in a fixed dock above the
  answer bar (hover shows an option's preview there, focus and picks keep it fixed; no dock for questions without previews); compact sheet under 560 pt. Minimum window 720 x 480.

## Known gaps

- Rune draws its own text fields; IME and dictation work, but there is no spell-check menu tuning.
  They carry accessible names ("Note for Auth method"…), yet in this Rune build they reach the
  macOS accessibility tree as unnamed groups, so automation can't `type` into them.
- The countdown ring assumes the hook's one-hour window.
- Window bounce and badge need the app to be bundled (`run.sh` does it); a bare binary only badges.
- No system notification on arrival (Rune has no notification API); the Dock bounce, badge and
  Dock menu stand in. The Dock menu itself was not driven live (it is the Dock's UI).
- "Undo Send" in the Call menu stays enabled outside the 5 s grace (menu items are static); it
  does nothing then.
- Within 7 s of a call's deadline a send leaves at once, without the undo window.
- Several sends from the same `huddle-send` fixture look identical in the rail except for
  their session id.
