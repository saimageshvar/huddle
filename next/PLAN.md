# Huddle Next — Rune and GPUI rewrites (overnight experiment)

Branch `next-gui`, worktree `~/creative-chaos/huddle-next`. Everything lives under `next/`.
The Swift app (`gui/`), the Go TUI and `~/.huddle/gui.sock` are never touched unless the user
runs a new app with `--live`.

## What Huddle is (the crux to keep)

A Claude Code agent pauses on `AskUserQuestion` (1-4 questions, 2-4 options each, optional
Markdown `preview` per option, optional multiSelect). The hook sends one JSON line over a Unix
socket and holds the connection open; the app shows the call, the user answers, the app writes one
JSON line back. A socket drop means the agent gave up (cancelled). Each call has a ~1 h deadline.

Core jobs, in order of importance:
1. **Inbox**: several calls from several sessions at once (project, branch, session title, short
   id, countdown). Answer in any order. Idle state when none.
2. **Answer**: per question — read the question, options (label, description, rendered preview of
   the focused option), single vs multi-select look different, "Something else" free text last.
3. **Discuss**: per-question chat with a side agent (`claude -p` stream-json) that has read the
   main transcript. Streaming replies, tool activity ("Reading the main conversation…"),
   error + retry, stop. A reply ending `PICK: Q2 a,c` becomes a one-click "Apply suggestion".
4. **Note** per question (sent as annotations). "Draft from discussion" asks the side agent.
   `/note …` in chat drafts a note.
5. **Submit** all answers (unanswered → skipped string), or **Send back** (reframe) chosen
   questions with a reason (draftable from discussion).
6. Model · Effort picker for the side agent (opus/sonnet/haiku × low/medium/high/max).

Dropped from the Swift app on purpose (YAGNI for an experiment): menu bar item, pasted images,
setup/uninstall CLI (the existing Swift hook is reused as-is), zoom.

## Architecture

```
next/
  core/        huddle-core  — plain Rust, no UI deps. Shared by both apps.
  rune-app/    huddle-rune  — own Cargo workspace (Rune needs [patch.crates-io]), path dep ../core
  gpui-app/    huddle-gpui  — own Cargo workspace, gpui + gpui-component from crates.io, path dep ../core
```

### huddle-core API (contract — both apps code against this)

```rust
// wire.rs — serde mirror of gui/Shared/Wire.swift, same JSON keys
pub struct Opt { pub label: String, pub description: Option<String>, pub preview: Option<String> }
pub struct Question { pub question: String, pub header: Option<String>,
                      #[serde(rename="multiSelect")] pub multi_select: Option<bool>, pub options: Vec<Opt> }
pub struct Request { session_id, cwd, transcript_path, title, branch, questions, deadline: i64, hook_pid: i32 }
pub struct Response { kind: String, answers: Option<HashMap<String,String>>,
                      annotations: Option<HashMap<String,HashMap<String,String>>>, reason: Option<String> }

// server.rs — std threads; the callback runs on a server thread, the UI marshals it to its loop
pub fn socket_path(live: bool, app: &str) -> PathBuf  // live: $HUDDLE_HOME/gui.sock; else $HUDDLE_HOME/next-<app>.sock
pub enum ServerEvent { Arrived { id: u64, request: Request, reply: Replier }, Dropped { id: u64 } }
pub struct Replier;  impl Replier { pub fn send(&self, r: &Response) -> bool }  // Clone, writes line + shutdown
pub fn listen(path: &Path, on: impl Fn(ServerEvent) + Send + Sync + 'static) -> io::Result<()>
   // Err(AddrInUse) if another app answers on that socket (never steals the Swift app's socket)

// call.rs — pure answer logic, unit-tested
pub struct Call { pub id: u64, pub request: Request, pub arrived: Instant/SystemTime, pub q: Vec<QState>, pub threads: Vec<Vec<ChatMsg>> , .. }
pub struct QState { picked: BTreeSet<usize>, other: String, note: String, flagged: bool, reason: String, drafting: bool, .. }
impl Call { select(qi, oi), clear(qi), answer_text(qi), answered(qi), answer_response(), send_back_response() -> Option<Response>,
            header(qi), session_name(), repo(), short_id(), remaining_secs(now) }
pub fn parse_pick(reply: &str) -> Option<(usize /*q*/, Vec<usize> /*options*/)>
pub const SKIPPED: &str = "(skipped: the user chose not to answer this question)";

// agent.rs — side agent, port of gui/App/Agent.swift (same prompt text, same CLI args)
pub enum AgentEvent { Delta(String), Tool(String), Done, Error(String) }
pub struct SideAgent;  // one per call, lazy
impl SideAgent { pub fn start(req: &Request, model: &str, effort: &str, resume: Option<String>,
                              on: impl Fn(u64 /*req id*/, AgentEvent) + Send + 'static) -> Option<Self>;
                 pub fn send(&self, req_id: u64, text: &str); pub fn stop(&mut self); pub fn session_id(&self) -> String }
// HUDDLE_FAKE_AGENT=1 → canned streamed Markdown reply (with a PICK line) for demos/headless tests.
pub fn chat_prompt(call, qi, text) / note_prompt(..) / reason_prompt(..)  // the [Qn: Header] tags

// prefs.rs — model/effort persisted to $HUDDLE_HOME/next-prefs.json
// fixtures.rs — demo_requests() -> Vec<Request>: 3 calls, rich Markdown/diff/ASCII previews, a multi-select, a 4-question call
// bin huddle-send: `huddle-send [--socket P] [fixture-index|file.json]` sends a request, prints the reply.
```

### Run modes (both apps)

- default / `--demo`: listen on `next-<app>.sock`, preload the fixtures. `huddle-send` can inject more.
- `--live`: listen on `$HUDDLE_HOME/gui.sock` — the existing Swift `huddle-hook` then talks to it
  unchanged. Refuses if the Swift app is running ("quit Huddle first").
- `--shot <state> <out.png>` (Rune headless; GPUI via `screencapture -l <windowid>`) for review.

## Design direction — "calm, tactile, quick"

Shared language so the two can be compared fairly; each app may diverge where its framework shines.

- **Layout**: three regions. Left rail: inbox (session cards with a thin countdown ring, unread
  dot). Center: the question — big readable question text, option cards, preview panel beneath
  or beside the focused option, note drawer. Right: discussion thread (collapsible).
  A question stepper at top (chips with ✓ when answered); a sticky bottom bar: "2 of 3 answered"
  + Send back + Submit (⌘↵).
- **Palette**: follows system light/dark. Warm neutral surfaces, one accent (indigo-violet),
  green for done, amber for < 5 min, red for expired. Meaning never by colour alone.
- **Type**: Inter / system sans for UI, a mono (JetBrains Mono / IBM Plex Mono / SF Mono) for
  previews and code. Question text 20-22 px; generous line height.
- **Motion** (springs, 120-250 ms): option card press + check morph, preview cross-fade on focus
  change, new call slides into the inbox with a soft glow, streaming text with a caret, the
  suggested option gets a gentle accent shimmer + "Suggested" tag, submit = card folds away with
  a "Sent ✓" toast, countdown ring drains smoothly.
- **Keyboard-first, mouse-complete**: 1-9 pick, ←/→ or Tab switch question, ↑/↓ move option
  focus, Space toggles, `o` something-else, `n` note, `/` chat, ⌘↵ submit, ⌘⇧↵ send back,
  ⌘1-9 jump call, Esc closes drawers. Every action also a visible clickable control, shortcuts
  shown as small keycaps on hover.
- **Empty state**: a calm "Listening" illustration-ish mark with the socket path and the last few
  answered calls.
- Copy: plain, short, sentence case.

## Work split

1. **core** — written by the orchestrator first (port of Wire/Server/Agent/Model), unit tests for
   answer/send-back/PICK parsing, `huddle-send`, fixtures. ~1 h. Both apps start with a framework
   spike meanwhile.
2. **rune-app** — child agent `rune` (opus), worktree dir `next/rune-app` only.
3. **gpui-app** — child agent `gpui` (opus), worktree dir `next/gpui-app` only.
   Each: spike (hello window, text input, scroll, markdown) → shell with fixtures → full flows →
   core integration (server + agent) → polish pass with screenshots → `run.sh` + `.app` bundle in
   `next/<app>/dist/` → README with run modes and a known-gaps list.
4. Orchestrator: review screenshots, drive each app with `huddle-send` end to end, commit on
   `next-gui`, morning report.

## Done means

- `cargo build --release` succeeds for both; `next/<app>/run.sh` launches a window in demo mode.
- From demo mode, a full pass works by keyboard and mouse: pick, other, multi-select, note,
  chat (fake agent and real claude), apply suggestion, submit, send back; `huddle-send` receives
  the correct JSON (same shape as the Swift app's).
- `--live` works with the real Swift hook (verified by the orchestrator with huddle-send against
  a temp HUDDLE_HOME, not the real one).
- Screenshots light + dark for: idle, call with preview, chat streaming, review/submit.

## Risks

- Rune is pre-release: text input / IME / multi-line editing maturity unknown → spike first;
  fall back to rune-edit or single-line inputs + expanding editor.
- GPUI on crates.io (0.2.x) vs gpui-component's required gpui version may mismatch → follow
  gpui-component's own Cargo pin (likely zed git rev).
- Build times (wgpu / zed deps) — separate target dirs, release builds only at the end.
- Markdown: Rune may have no markdown widget → use pulldown-cmark into own blocks. gpui-component
  has a markdown/TextView.

## Revisions after advisor review (binding — these override anything above)

Core is built and tested (`cargo test` in next/core: socket round trip + drop, answer/send-back,
PICK parsing, fake agent stream + note draft). The real API is in `core/src/lib.rs` — read it, it
is the contract. Notable: `Call` owns its side agent; the UI only calls `call.set_agent_sink(..)`
with a closure that hops `(req_id, AgentEvent)` onto the UI loop and then calls
`call.handle(req_id, ev)` (returns `Option<Notice>` for toasts / unread dots). Call `call.tick()`
once a second. `Replier` closes the socket when dropped unsent; no `Dropped` after a reply.

- **GPUI**: depend on `gpui-component = "0.12"` and `gpui = { package = "gpui-pre", version = "=0.3.15" }`
  (what gpui-component pins; crates.io `gpui` 0.2.2 is too old). Only Command Line Tools are
  installed (`xcrun metal` missing) → enable gpui's `runtime_shaders` feature.
- **Rune**: pin git rev `45e2375524e64ba4b45ea3f1800056c8a6774f91`, copy its `[patch.crates-io]`
  block, copy its `rust-toolchain.toml` (1.99.1). rune-kit already has markdown, diff, split,
  sidebar, text_input — use them. Headless capture is `--snap/--script` (needs `tooling` feature
  in debug). Start from `examples/hello` and `crates/rune/README.md`.
- **Safety (hard rules)**: never touch `~/.huddle/gui.sock`, `gui/`, `~/.claude/settings.json`, the
  running Swift Huddle (pid in baseline.txt). Kill only PIDs you started; never pkill/killall by
  name. Any `--live` test uses `HUDDLE_HOME=/tmp/hn-<app>` (short: sun_path is 104 bytes). Distinct
  app name + bundle id (`dev.huddle.next.rune` / `.gpui`).
- **Arrival signal** (menu bar dropped): on Arrived, bounce the dock icon once and badge it with the
  waiting count; bring the window forward without stealing key focus if the user is typing elsewhere.
- **Key-focus rule**: bare-key shortcuts (1-9, o, n, /, Space, arrows) are dead while a text field has
  focus; Esc leaves the field. Cmd-shortcuts always work.
- **Previews**: diff / ASCII / code previews render mono and scroll horizontally, never wrap.
- **Fonts**: bundle Inter + a mono (Rune: its theme crates ship Inter + IBM Plex Mono) or use system
  SF / SF Mono; never rely on an uninstalled font.
- **Design**: the common case is ONE call with ONE question — design that first; collapse the inbox
  rail and the question stepper when there is only one. Each app must have one signature
  interaction that shows off its framework (Rune: springs/matched-geometry/glass — see
  examples/matched, glass-card, motion-bento; GPUI: a keyboard-first command palette ⌘K over all
  actions). Creativity over parity.
- **Time gates** (now ≈ 00:25): spike done by 01:30, feature freeze 04:00, stop polishing 05:00,
  report by 05:20. Cut order if late: reason drafting → /note in chat → model picker → send back →
  second theme. Never cut: inbox, answer, preview, submit, streaming chat.
- **Done means, added**: launch via `open dist/<App>.app` (minimal PATH, claude lookup works);
  cancel test (kill huddle-send mid-call → call shows "Agent stopped waiting"); two concurrent
  calls; expiry (fixture 2 has 4 min); no orphan `huddle [Hdl]` processes after quit; README with a
  60-second try-it and how to go live and back.
