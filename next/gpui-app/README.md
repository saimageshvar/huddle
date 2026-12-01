# Huddle · GPUI

Huddle rebuilt on [GPUI](https://gpui.rs) (Zed's UI framework) with
[gpui-component](https://crates.io/crates/gpui-component) 0.12. It answers Claude Code's
`AskUserQuestion` calls: an inbox of waiting calls, option cards with live previews, a side
assistant per question, notes, submit and send back. The signature interaction is a **⌘K command
palette over every action**, with the options of the current question at the top of the list.

## Try it in 60 seconds

```sh
cd next/gpui-app
./run.sh                      # release build, then a window with three demo calls
```

1. Press `1` to pick the first option and watch the preview follow your cursor (`↑`/`↓`).
2. Press `→` for the next question, `2` to answer it.
3. Press `⌘K`, type `note`, `↵`. Write something, `esc`.
4. Press `/`, ask "which one?", `↵`. The assistant streams a reply; if it recommends something,
   the option gets a **Suggested** tag and `A` applies it.
5. `⌘↵` submits; you get 5 seconds to `⌘Z` before it reaches the agent. In demo mode the JSON
   the hook would receive is printed to stdout.
6. Press `?` for every shortcut. Drag the discussion's left edge to make room for wide tables.

Send a real call from another terminal (the reply prints when you submit):

```sh
cargo build --manifest-path ../core/Cargo.toml --target-dir target/core --bin huddle-send
target/core/debug/huddle-send --socket ~/.huddle/next-gpui.sock 1
```

## Run modes

| Command | What it does |
|---|---|
| `./run.sh` | Demo: listens on `$HUDDLE_HOME/next-gpui.sock` (default `~/.huddle`), preloads 3 fixture calls. Side assistant is real `claude`. |
| `./run.sh --empty` | Same socket, no fixtures: the idle "Listening" screen. |
| `HUDDLE_FAKE_AGENT=1 ./run.sh` | Canned streamed assistant replies, no `claude` needed. |
| `./run.sh --theme dark` | Force a theme (default follows the system; `⌘⇧L` toggles). |
| `./run.sh --live` | Listens on `$HUDDLE_HOME/gui.sock`, the socket the existing Swift `huddle-hook` dials. Refuses to start while another Huddle answers there. |
| `open "dist/Huddle GPUI.app"` | The bundle (`tools/bundle.sh` builds it). Works from Finder with a minimal PATH; `claude` is found in the usual install places. |
| `--size 820x640` | Initial window size (layout tests). |
| `--shot <state>` | Preset UI state for screenshots: `idle preview multi chat palette review sendback single`. `tools/shot.sh <state> light\|dark out.png` captures only this window. |

## Go live, and back

1. Quit the Swift Huddle app (menu bar → Quit). Its hook keeps working; it just has nobody to talk to.
2. `./run.sh --live` (or `open "dist/Huddle GPUI.app" --args --live`). Questions from every Claude
   Code session now land here.
3. To go back: quit this app (`⌘Q`) and start the Swift Huddle again. Nothing was changed on disk
   besides `~/.huddle/next-prefs.json` (assistant model/effort, shared with core) and
   `~/.huddle/next-gpui-ui.json` (discussion open/width, theme).

To try live mode without touching your real setup: `HUDDLE_HOME=/tmp/hn-gpui ./run.sh --live`, then
`huddle-send --socket /tmp/hn-gpui/gui.sock 0`.

## Keys

Bare keys only act when no text field has focus; `esc` leaves a field. ⌘ keys work everywhere.

| Key | Action | Key | Action |
|---|---|---|---|
| `⌘K` | command palette | `1`–`9` | pick option |
| `↑` `↓` / `j` `k` | move focus | `space` `↵` | toggle focused option |
| `←` `→` / `tab` | previous / next question | `o` | something else (free text) |
| `n` | note | `/` | ask the assistant |
| `a` | apply the assistant's suggestion | `x` | clear the answer |
| `⌘↵` | submit | `⌘⇧↵` | send back (twice: open, then send) |
| `⌘1`–`⌘9` | jump to call | `⌘\` | show / hide the discussion |
| `⌘.` | stop the reply | `⌘⇧L` | light / dark |
| `⌘Z` | undo a send (5 s grace; none in the last 7 s) | `?` | keyboard sheet |

## Building

- Rust **1.100.1** (pinned in `rust-toolchain.toml`; gpui-pre 0.3.15 uses `str::trim_prefix`).
- `gpui = gpui-pre 0.3.15` as gpui-component 0.12 pins it, plus `gpui-pre-platform` with
  `runtime_shaders` (only the Command Line Tools are installed, so Metal shaders compile at runtime).
- Own Cargo workspace; path dependency on `../core` (huddle-core), which owns the wire format,
  socket server, answer logic and side agent.

## Seeing the UI without a person

`screencapture -l <window id>` works here (Screen Recording is granted): `tools/winid.swift` finds the
window id for our pid, `tools/shot.sh` launches a preset state and captures it, and `tools/e2e.sh`
drives a full pass through the real socket by sending key presses to this app only
(`agent-desktop press --app huddle-gpui …`) and prints the JSON the hook received.
`tools/shots.sh <dir>` captures every preset in light and dark, `tools/depth.sh` runs 7 calls with
one expiring in an 820×640 window, `tools/chat-depth.sh <dir> [model]` streams a long real-claude
reply, stops it and follows up (a bogus model exercises the error path). `ROUNDS.md` logs each
critique-and-fix round with its screenshots.

## Known gaps

- Dock badge and bounce use AppKit directly; there is no menu bar item (dropped on purpose).
- `⌘Q` quits through the app menu; agent-desktop needs `--force` to send it.
- Pasted images, setup/uninstall and zoom from the Swift app are not ported.
- GPUI's accessibility tree is thin, so automated tests drive the app with key presses, not refs.
- No filter/search field in the rail: `⌘1`–`⌘9` use each call's stable number (shown when ⌘ is held).
- A written send-back reason always wins over answers on `⌘↵`; ⌘K "Discard the send-back reason" removes it.
- No undo window when a call has under 7 s left; the reply goes at once.
- Measured CPU: ~0.2% idle, 6–8% while streaming a reply (release build).

Screenshots of the main states, light and dark: `shots/`.
