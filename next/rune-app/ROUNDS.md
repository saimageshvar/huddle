# Huddle Rune — improvement rounds

Base (00:40): full flow works. `cargo test` covers socket → keyboard/mouse → reply JSON, note,
send back with reason, cancel, fake-agent chat → Apply suggestion. Live window checked with
agent-desktop: socket call answered by clicks, real `claude` chat from the `open`-launched .app,
no orphan `huddle [Hdl]` after quit, `--live` on a temp HUDDLE_HOME and refusal when the socket
is taken. Screenshots: `shots/base/*-{light,dark}.png`, `shots/live-*.png`, `shots/strip-submit.png`.

## Feature round 1 — undo after send, keyboard cheat sheet
- Saw: a slipped ⌘↵ was final; shortcuts were only discoverable from the README.
- Changed: Submit/Send back now fold the sheet into a "Sending" pill with a draining ring and
  **Undo ⌘Z** for 3 s; undo flies the pill back into the sheet with picks intact. The reply
  leaves when the ring empties (or on quit). A hook that drops during the grace shows
  "Not delivered". `?` (or the titlebar ?) opens a frosted-glass cheat sheet. Tests cover ⌘Z.
- Shots: `shots/f1/strip-undo.png`, `shots/f1/undo-{light,dark}.png`, `shots/f1/help-{light,dark}.png`.

## Feature round 2 — quick replies, copy thread, discussed markers
- Saw: after the first reply the chat only offered a blank composer; no way to take a
  discussion elsewhere; nothing showed which questions had been talked through.
- Changed: chips above the composer ("What would you pick?", "Explain the options",
  "Draft a note" when there is something to draft); a copy button puts the thread on the
  clipboard as plain text; a small chat glyph marks discussed questions in the stepper and
  discussed calls in the inbox rail.
- Shots: `shots/f2/chat-{light,dark}.png`.

## UX round 1 — orchestrator review of the base shots
- Saw: countdown ring read as an empty outline; preview repeated the option title (eyebrow +
  heading); with Discuss open the preview fell below the fold; "Auth method · Pick one"
  repeated the stepper chip; keyboard focus (grey fill) looked like a selection.
- Changed: ring drains over the hour in the accent colour (amber < 5 min, red expired); the
  eyebrow is dropped when the preview opens with a heading; when the sheet is narrow the preview
  expands inline under the focused card; the sub-line shows only "Pick one" / "Choose any" when
  a stepper is visible; focus is a neutral 1.5 pt ring, selection is the violet puck; table
  headers and code blocks use the paper palette instead of the kit's peach.
- Shots: `shots/ux1/{one,multi,chat}-{light,dark}.png`.

## Feature round 3 — answered history, arrival glow
- Saw: once sent, a call's answers were gone (only a one-line summary); a new call joining a
  busy inbox was easy to miss.
- Changed: every sent call keeps what went out per question (answer or send-back reason, plus
  the note). Recent rows on the idle screen and a "Sent" footer in the inbox rail unfold on
  click (chevron springs round). Unopened calls in the rail breathe a soft violet edge until
  you look at them. Preview sits beside the options again whenever the sheet is ≥ 760 pt.
- Shots: `shots/f3/idle-{light,dark}.png` (history unfolded), `shots/f3/inbox-{light,dark}.png`.

## UX round 2 — my own critique pass
- Saw: `payments` in a question showed raw backticks; the streaming caret sat on its own line
  under the reply; a one-question bar showed a lone progress dot; an untitled session printed
  its repo twice ("ledger-core / ledger-core").
- Changed: backtick runs in questions, labels and descriptions render as mono inline-code chips;
  the caret rides the end of the streaming text; progress dots only for 2+ questions; the repo
  is shown once when the session has no title (sheet header and rail).
- Shots: `shots/ux2/{ledger,chat,one}-{light,dark}.png`.

## UX round 3 — independent advisor critique (PNGs only)
- Saw (advisor, ranked): opened note/send-back editors scrolled under the frosted bar; unseen
  rail rows (lilac glow) looked more selected than the selected one; grey focus border read as
  "chosen"; a saturated Submit at 0 answers; send-back state still said "2 will be skipped";
  two identical "Send back" labels; the toast covered the next sheet's actions; "(Recommended)"
  sat as title text beside a "Suggested" chip; "58 min" ambiguous; ⌘n keycaps truncating rail
  text; idle socket path too loud and expanded history repeated its summary.
- Changed: scroll margin keeps revealed fields clear of the bar, and `n`, `o`, Send back and
  the drawer chips scroll their editor into view; the arrival edge is a faint 1 pt breathing
  line, no fill; focus is a 1 pt violet ring at 45 %, selection is fill + check, titles stay ink;
  Submit steps down to the quiet style at 0 answers ("Nothing answered yet"); with a send-back
  ready the bar says "1 question to send back" and Send back takes the accent; inline action is
  "Send Q1 back"; the toast sits at the bottom edge; "(Recommended)" becomes a quiet outline
  chip; timer reads "41 min left" and turns amber under 10 min; the rail shows a 2/4 progress
  pill (⌘n is in the tooltip and cheat sheet) and repo · branch; socket path is 11 pt
  tertiary; an unfolded history row hides its one-line summary.
- Shots: `shots/ux3/{one,multi,chat,back,idle,undo}-{light,dark}.png`, `shots/ux3/note-typed-light.png`.

## UX round 4 — live keyboard-only pass + window sizes
- Did: on the real window (agent-desktop, headed key presses to this app only) answered the
  4-question onboarding call by keyboard alone — ⌘4, 1, →, 1 3, →, 1, →, 2, ⌘↵ — and checked
  the reply over the socket: multi-select came back "Workspace name, Pick a template", the
  untouched question as the skipped string. Rendered 800×560 and 1440×900.
- Saw: macOS's blue focus ring on our buttons; at 0 answers "Nothing answered yet" + "2 will be
  skipped" said the same thing twice; at 800 pt with Discuss open the option label was squeezed
  to one word per line by its chips, the bar's status overlapped "Send back…", the composer
  placeholder wrapped.
- Changed: focus ring is the violet accent everywhere; the 0-answer sub-line reads "Submit
  skips all of them" (multi-question only); the sheet knows its width — under 560 pt it tightens
  padding, drops the progress dots and skip line, shows Send back as an icon, and narrows the
  discussion to 320 pt; option chips wrap under the label; placeholder is "Ask about <header>…"
  (`/note` moved to the cheat sheet).
- Shots: `shots/live-kbd-before-submit.png`, `shots/ux4/{chat,multi,one}-{800x560,1440x900}.png`.

## Feature round 4 — robustness under load: many calls, expiry, idle cost
- Did (live window, release build): 9 calls in the inbox; a call with a 5 s deadline over the
  real socket; idle CPU sampled with `top`.
- Saw: ~18 % CPU while idle — the breathing arrival edges and "Suggested" tags redrew every
  frame; the rail had no scroll; an expired call kept the hook's connection open until
  dismissed (huddle-core holds the replier until the Call is dropped); the expired pill said
  "Closed" in red and the bar still said "Nothing answered yet".
- Changed: `App::ambient_fps(24)` for unsteered motion; arrival edge and "Suggested" are static
  (new calls are marked by their dot and slide in); idle CPU with 9 calls is now ~0.8 %. The
  rail's call list scrolls with an edge fade, the Sent footer stays pinned. Expired sheets show
  their banner for 10 s, then file themselves under Sent, which releases the hook (verified:
  huddle-send prints "cancelled"); pill reads "Expired"/"Stopped", bar reads "Nothing was sent".
  Idle copy says which mode you are in.
- Shots: `shots/live-nine-calls.png`, `shots/live-expired.png`, `shots/live-expired-filed.png`.

## UX round 5 — real `claude`: long reply, stop, error, retry
- Did (live, `open`-launched .app, real `claude -p`): asked for a three-way comparison table plus
  a 40-line TypeScript sketch; stopped it mid-stream; relaunched with a bogus model in prefs to
  force an error; switched model from the menu and pressed Retry.
- Saw: the long reply streams smoothly, sticks to the bottom, and long code lines scroll
  sideways instead of wrapping. Stopping after the final line left "PICK: Q1 a" printed raw with
  "(stopped)" as a paragraph and no Apply button; quick-reply chips overflowed the panel; the
  model menu stayed open (and modal) after a pick, hiding Retry; the error told you to "Run
  --model"; an unknown model showed as "Sonnet".
- Changed: a stopped reply strips its PICK line, still offers Apply suggestion, and ends with a
  small "Stopped" tag; chips wrap; choosing a model or effort closes the menu; model errors add
  "Pick another model in the menu above, then Retry."; the chip shows the real model id when it
  is not one of the three. Retry then produced a full answer and Apply suggestion.
- Shots: `shots/ux5/live-long-streaming.png`, `live-long-stopped.png`, `live-chat-error.png`,
  `live-chat-retried.png`, `shots/ux5/chat-{light,dark}.png`.

## Feature round 5 — review page for multi-question calls
- Saw: with 2–4 questions there was no single place to check what would be sent before ⌘↵;
  notes and send-back reasons were hidden in their drawers.
- Changed: a "Review" chip closes the stepper (→ past the last question, or Enter on an answered
  last question, lands there). It lists every question with its answer, "Skipped", or the
  send-back reason, plus the note; clicking a row jumps back to that question. Digits are inert
  on the review page. New test `arrows_walk_questions_then_review`.
- Shots: `shots/f5/review-{light,dark}.png`.
- Addendum (same round): arrivals now *animate*. Rune lands commits that no input caused
  (`AppHandle::update`, `poll`) at once, so new calls, dropped hooks and expiry filing used to
  snap in. Those handlers now call `tx.animated()`. On the idle screen the violet listening dot
  is matched to the next call's sheet, so the first call blooms out of it. Strip:
  `shots/f5/strip-arrive.png` (scene `arrive`).

## UX round 6 — fresh advisor critique (PNGs only, craft focus)
- Saw (advisor): footer contents didn't share edges with the content column; the 15 pt call
  title competed with the question; "No preview" was a big dead box; the focused option was
  barely distinguishable; review rows narrower than their header, chevrons top-aligned; preview
  padding uneven (heading margin on top); the stepper divider sat high; "?" was a bare glyph; the
  idle screen showed a raw socket path. Also seen myself: quick replies showed while a reply was
  still arriving. Frame cost of the send flight measured: p50 0.16 ms, p99 1.3 ms, 0/197 frames
  over budget.
- Changed: the bar's contents sit in the sheet's 880 pt content column; the call title moved
  into one quiet 13 pt line with repo · branch · id beside the timer, so the question is the
  hero; "No preview for this option" is a small quiet line; focus is a 1.5 pt violet ring with a
  3 % tint; review rows span the column with centred chevrons; preview headings start flush;
  stepper items centre on the divider; "?" is a 24 pt round button; in demo mode the idle
  screen offers a copyable `huddle-send --socket … 0` chip; quick replies wait for the reply.
- Not taken: fading content above the footer (it's the frosted bar, intended); collapsing the
  preview pane when the focused option has none (would make the layout jump on hover).
- Shots: `shots/ux6/{one,multi,review,idle,other,chat}-{light,dark}.png`.

## Feature round 6 — rolling count, call cycling
- Saw: the "N waiting" pill changed its number in a blink, the one place the app reports load;
  with many calls there was no relative way to move through them.
- Changed: the count is a rune-kit `RollingText` odometer on the pop spring (digits roll out and
  in as calls land and leave); ⌘[ / ⌘] step to the previous / next call (cheat sheet + README).
- Shots: `shots/f6/strip-count.png` (3 → 2 as a call is sent).

## UX round 7 — first-time-user pass + cross-check with the GPUI build
- Did: a subagent with no prior context drove the live window (agent-desktop) through answering,
  keyboard use, discussing, notes, send back and undo (screenshots in `shots/ftu/`); huddle-44
  forwarded the GPUI build's first-timer findings to check here.
- Saw: ⌘↵ on an untouched call sent every question as skipped (the 3 s undo softened it but it
  was still a trap); the preview pane appeared and vanished between questions of one call, so the
  options jumped width; a diff preview wrapped a long line; "Keep this question" was ambiguous
  in the send-back drawer.
- Changed: at zero answers the primary action reads **Skip all** (or Skip) in the quiet style and
  the first press only explains ("Pick an option, or press Skip all again…"); a second press
  within 3 s sends. A call with previews anywhere keeps the pane for every question ("No
  previews for this question"), so the layout holds still while stepping. Diff cards scroll
  sideways instead of wrapping. The drawer chip reads "Don't send it back". New test
  `submitting_nothing_asks_first` (5 tests).
- Shots: `shots/ux7/skip-explain-{light,dark}.png`, `shots/ux7/q2-stable-{light,dark}.png`,
  first-timer captures `shots/ftu/*.png`.

## UX round 8 — the first-timer's findings (report saved in `shots/ftu/REPORT.md`)
- Saw (live, newcomer, older build): undo took 3 tries (3 s too short; ⌘Z typed into the
  Discuss field; nothing confirmed the undo); after Esc from the Discuss field, Tab/→ did
  nothing; Tab parked a second focus ring on the footer while digits picked options; the
  send-back pill said the whole call was going back; nothing moved on after a pick. (Several of
  its other points — clipped editors, "(Recommended)", timer wording, footer/content alignment,
  two send-back labels, raw socket path — were already fixed in UX 3/6/7 by the time it reported;
  rune-critic's late list overlapped those too.)
- Changed: grace is 5 s; ⌘Z undoes a pending send from anywhere, text fields included; an undo
  ends with a brief "Restored · Nothing was sent" pill; the send-back pill names what goes back
  and what is kept ("Q4 back, 3 answers kept"); Tab, arrows and digits are routed through the
  app's keyboard model whatever control has focus (one focus story, and Esc-from-field no
  longer strands you); a first single-choice pick advances to the next question 0.55 s later,
  after the puck lands. Test `keys_work_after_leaving_a_field_and_with_a_focused_button`
  (6 tests).
- Not done: rune-kit text areas report as AX groups rather than text fields (framework-level);
  the side agent says "a/b" while the UI numbers options 1/2 (the prompt lives in huddle-core).
- Shots: `shots/ux8/sendback-toast-{light,dark}.png`, `shots/ux8/restored-{light,dark}.png`,
  `shots/ux8/restored-pill-light.png`.

## Feature round 7 — inbox filter; auto-advance narrowed (huddle-44 pushback)
- Saw: with 6+ calls the rail becomes a list to hunt through. huddle-44 pointed out that
  auto-advancing after every first pick hid the preview you just chose and fought mouse users
  comparing options.
- Changed: from 6 waiting calls a filter field sits atop the rail (⌘F; matches title, repo,
  branch; "3 of 9" under it). Auto-advance now only follows a key pick (digit, Space, Return)
  of an option without a preview and never while Discuss is open; otherwise the next stepper
  chip (or Review) gets a soft violet nudge instead. Core now numbers options in the side
  agent's prompt and PICK lines (huddle-44, 126a8f9); the app reads both forms through core.
  Tests cover nudge vs advance (6 tests).
- Shots: `shots/f7/crowd-{light,dark}.png` (scene `crowd`), `shots/f7/nudge-{light,dark}.png`.

## Feature round 8 — Sent history survives restarts
- Saw: quitting (or a crash) wiped the Recent list and the rail's Sent footer, the only record
  of what you told your agents overnight.
- Changed: the last 20 sent calls (title, repo, outcome, time, per-question answer/reason/note)
  are written to `$HUDDLE_HOME/next-rune-history.json` and loaded on launch; headless runs and
  tests never read or write it. Verified live: answered a call on a temp HUDDLE_HOME, quit,
  relaunched — it is under Recent and unfolds.
- Shots: `shots/f8/live-history-after-restart.png`.

## UX round 9 — fresh advisor critique (PNGs only)
- Saw: focus and selection still shared violet border + tint; the Sent toast covered the
  footer's status; progress mixed long pills with tiny dots that vanished in light; send-back
  state kept a stale sub-line; light mode felt flat (sheet barely off the window, hairline
  cards); rail titles cut at ~20 characters.
- Changed: focus is a 2 pt violet ring with no tint (tint + filled check = selected); option
  cards sit on paper with a 1 pt bottom shadow; the window is ~2 % darker in light so the sheet
  lifts; the toast rides 84 pt up, just above the footer; progress is equal 16×4 pt segments
  (empty at 14 % ink); with a send-back ready the bar reads "1 question to send back / The agent
  will ask Q1 again"; rail titles wrap to two lines; a question without previews leaves the pane
  as a quiet borderless line.
- Not taken: collapsing the preview column for questions without previews (keeps the layout
  still while stepping, per UX 7); typographic widow control (no balance option in Rune text).
- Shots: `shots/ux9/{one,multi,back,toast}-{light,dark}.png`.

## Feature 9: native menus

- Seen: every action lived only in keys and buttons; a Mac user looking in the menu bar found
  nothing but Edit and Window, and no way to learn ⌘[ ⌘] or ⌘F without opening the cheat sheet.
- Changed: **Call** menu (Submit ⌘↵, Send Back… ⌘⇧↵, Undo Send ⌘Z, Previous/Next Call ⌘[ ⌘],
  Filter Inbox ⌘F) and **View** menu (Discuss ⌘/, Keyboard Shortcuts ?). Every item is
  `keys_first`, so a text field or the app's own key handling still sees the key first (typing
  `?` in a field types it; ⌘Z in a field is text undo). Call cycling moved into
  `Huddle::step_call`, shared by keys and menu.
- Checked live: menu bar snapshot shows both menus; picking Keyboard Shortcuts opens the sheet.
- Shots: `shots/f9/menu-help.png`.

## UX 10: one action in the send-back bar, plain answers, findable filter

- Seen (advisor on 17 PNGs): with the send-back drawer open the bar showed violet Send back
  *and* Skip all ⌘↵, so a habitual ⌘↵ skipped the call mid-reason; Skip all wore Submit's arrow;
  "(Recommended)" leaked verbatim into review, the status line, Sent and Apply suggestion; dark
  card borders and small labels too faint; the filter had no glyph, no clear and hid the open
  call silently.
- Changed: drawer open with a reason → the bar offers only **Send back ⌘↵** (rightmost), and
  ⌘↵ sends it back; Skip/Skip all drop the arrow icon; helper reads "Pick an answer, or skip and
  let the agent decide"; `look::bare` drops "(Recommended)" everywhere but the option card's
  chip (the reply to the agent is unchanged); dark `line` 0.345 and `ink3` 0.68; filter field
  gets a magnifier, a clear ×, and "3 of 9 · open call hidden".
- Not taken: collapsing the empty preview column (layout stability across questions, UX 7);
  the empty table header in the chat scene comes from the core fixture's Markdown; the clipped
  drawer in the `back` still is a static capture (live, opening the drawer scrolls it into view).
- Shots: `shots/ux10/before/*` (critiqued), `shots/ux10/{one,back,review,crowd,chat,idle}-{light,dark}.png`.

## Feature 10: correctness round (independent reviewer)

- Seen (reviewer subagent on src/*.rs, prompted with huddle-44's four GPUI defect classes):
  - a second chat message on the same question while a reply streamed misrouted both replies,
    because core routes events to the thread's last live bubble;
  - assistant events for a call in its undo grace were dropped, so after ⌘Z the bubble stayed
    "Thinking…", the composer stuck on Stop and a drafted note was lost;
  - a deadline passing during the grace still sent the reply;
  - Apply could offer a multi-select PICK cut short by Stop;
  - Retry on a call that is no longer live deleted the user's message.
- Changed: one ask in flight per question; `agent_event` finds the call in `pending` too; the
  grace commit ticks the call first; a stopped reply keeps only single-select picks; Retry is
  hidden and refused on a call that is no longer live. The send-back drawer also scrolls along
  as its reason field grows. New test `a_reply_finishing_during_the_grace_survives_undo`.
- Verified clean, live with `huddle-send`: closing the window or picking Quit during the grace
  delivers the held answer (`on_quit` → `shutdown` → `commit_pending`). A failed send is filed
  as "Not delivered".

## UX 11: first-timer live pass (agent-desktop, fake assistant)

- Seen: after "Don't send it back" every bare key went dead for the rest of the call (the
  reason field kept its focus flag after the drawer closed, so the app thought you were
  typing); Space on a question pressed whichever button a click had left focused (it flagged
  Q2 for send-back instead of picking); the footer never said that sending one question back
  skips the unanswered rest; the rail vanished when the queue drained to one, jumping the
  layout and hiding Sent; two calls from the same repo were indistinguishable, and an untitled
  call's header showed a dangling "·".
- Changed: `typing()` counts only fields on screen (selected call, open drawer, open
  Discuss); Space joins the keys the root routes to the question; send-back sub-line reads
  "The agent will ask Q1 again · 1 unanswered skipped"; the rail stays once there is Sent
  history; same-name calls show their session id in the rail; the dot only separates a
  title from its repo. New test `keys_live_again_after_a_drawer_closes_under_its_field`.
- Not taken: auto-advance on a pick with a preview (deliberate, per huddle-44's pushback);
  more menu items (next question, note) and a Help menu; enabling "Undo Send" only during the
  grace (static menu items).
- Shots: `/tmp/hn-ftu3/*.png` (pass), `shots/ux11/{back,crowd,one}-{light,dark}.png`.

## Feature 11: question menu items, Help menu, sideways-scroll cue

- Seen (first-timer pass): no menu path to change question or add a note; no Help menu; wide
  code in a preview was cut at the right edge with nothing saying it scrolls.
- Changed: Call menu gains Previous Question ←, Next Question →, Add a Note N (no key
  equivalents, so those bare keys stay with text fields; the key is shown in the title); Help
  menu → Huddle Keyboard Shortcuts; a preview's code and diff blocks fade 20 pt at the edge
  they overflow (`scroll_edge_fade` on the `scroll_x` frame).
- Checked live: Next Question → Q2, Add a Note opens the focused note field.
- Shots: `shots/f11/menu-next-note.png`, `shots/f11/one-narrow-light.png`.

## UX 12: countdown stays in view, arriving at a call listens for keys

- Seen (first-timer pass): writing a note on a call with 4 minutes left scrolled the amber
  countdown away; after a submit the next call's Discuss composer still held focus from
  earlier, so the next bare keys typed into it.
- Changed: the call header (title, repo, branch, countdown) is `sticky_top` with a soft
  shadow while stuck; selecting a call, or landing on one after a send or removal, rests all
  of its fields (`Huddle::rest_fields`), so keys go to the question.
- Shots: `shots/ux12/note-short-{light,dark}.png` (1080×560, note typed, header stuck),
  `shots/ux12/one-light.png`.

## Feature 12: the review page takes numbers

- Seen (first-timer pass): on Review nothing answered to the keyboard except arrows; the only
  way to change an answer was the mouse.
- Changed: on Review, `1`–`n` open that question (digits never pick there); each row's label
  reads "1 · Auth method"; the lede says "Click a row, or press its number, to change it." The
  arrows test now covers it.
- Shots: `shots/f12/review-{light,dark}.png`.

## UX 13: craft pass (advisor on PNGs + send strip)

- Seen: Recent times didn't share a right edge (only the expanded row had a chevron); the
  unread dot drifted off the count pill's axis; the help sheet sat on a paper veil and read
  flat; the Sending pill had little lift; violet was overspent in Discuss (my bubbles were
  mauve); idle showed the raw home path; content read as "sliced" under the footer.
- Changed: every Recent row reserves the chevron slot; dot centred under the n/N pill at 8 pt;
  help scrim is ink 14 %; toast pill gets a second contact shadow; my bubbles are ink 6 %;
  paths show `~`; footer frost 0.88; keycaps are lowercase everywhere (uppercase O in mono read
  as zero).
- Not taken: green → ink for answered ticks/progress (green is the "done" status, distinct from
  violet "selected"; recorded as a decision); re-shooting the fold strip at 16 ms (the motion
  was verified frame by frame in earlier rounds, `shots/f*/strip-*`).
- Shots: `shots/ux13/before/*` (critiqued), `shots/ux13/{idle,chat,help,undo,multi}-{light,dark}.png`.

## Feature 13: Dock menu of waiting calls

- Changed: the Dock icon's menu lists every live waiting call (`rune::set_jump_list`, refreshed
  with the badge on arrival, send, removal and expiry); picking one arrives as
  `huddle-call:ID` through `on_open_url` and opens that call. Also, while a reply streams,
  complete `PICK:` lines are hidden from the bubble (core's split_pick now finds PICK anywhere;
  this covers the moment before Done). New test `a_dock_menu_pick_opens_that_call`.
- Idle recheck: ~1.2 % CPU with nine calls waiting (cputime over 30 s); headless crowd + send
  flight: p50 0.22 ms, p99 1.4 ms, 0 frames over budget.
- Not verified live: the Dock menu itself (that is the Dock's UI, not this app's window).

## UX 14: second first-timer pass (agent-desktop, 7 calls, fake assistant)

- Seen (two data losses):
  1. Flag Q1 with a reason, Esc out of the drawer, answer Q2, ⌘↵ from Review → the reply was
     a plain answer with Q1 skipped and the reason gone (the bar had gone back to Submit once
     the drawer closed).
  2. ⌘↵ with 14 s left: the call expired inside the 5 s hold and the answer never arrived.
  Also: ⌘1–⌘9 ignored the filter; the filter kept focus after a jump or a send, so digits
  typed into it; Return in the filter only blurred it; "Draft from discussion" opened the
  note below the fold.
- Changed: a written send-back reason makes Send back ⌘↵ the bar's only action and ⌘↵'s
  meaning whether or not the drawer is open, and the status reads "N question to send back";
  within GRACE + 2 s of the deadline a send leaves at once (no undo offered); ⌘n counts the
  visible rows; landing on a call rests the filter too; Return in the filter opens the first
  match; drafting a note scrolls it into view. New tests
  `a_written_send_back_reason_survives_submit`, `cmd_digits_count_the_filtered_rows`.
- Not taken: identical duplicates from the same fixture (same title and session id, a test
  artefact); naming the reason/note fields for accessibility (Rune kit TextArea exposes a
  group); Review tab clipping at 640 pt with Discuss open.
- Shots: `/tmp/hn-ftu4/*.png` (pass), `shots/ux14/{back,review,crowd}-{light,dark}.png`.

## Feature 14: real-assistant test, stepper that scrolls

- Changed: `real_claude_answers_with_a_pick` (ignored by default; `cargo test -- --ignored
  real_claude`) drives the real `claude -p` through the side chat and checks the reply finishes,
  carries a parsed pick, hides its PICK line and leaks nothing from the user's own hooks or
  CLAUDE.md (core now runs the side agent with `--setting-sources ""`). Run at 02:10: 4 s, "Online
  with pt-osc is safest…", pick Q1 option 1. The question stepper scrolls sideways with a fade
  instead of clipping Review when many or long question names meet a narrow sheet.
- Shots: `shots/f14/chat-narrow.png`, `shots/f14/one-light.png`.

## UX 15: motion audit (advisor on fine strips) — investigated, not changed

- Seen (`shots/ux15/before/{puck-1to3,fold,undo,arrive}.png`, 33–50 ms frames): the puck is
  one object with a calm ~6 px overshoot (kept). Fold, undo and arrive read as two layers
  cross-fading rather than one morphing surface: the sheet's words fade in place while the
  matched surface shrinks to the pill and passes through a grey mid-tone (white card → ink
  pill); "Listening" shows through from the first frame; on undo the Sending pill and the
  Restored pill overlap for ~100 ms.
- Tried: `transition_motion` (fast exit for the sheet, late ease-in for idle and the toast),
  and dropping `Tx::motion` on the send. Neither changed a frame — even a 2 s idle fade-in
  showed full opacity 0.3 s after ⌘↵ — so this swap's presence transitions are not being
  driven the way the API reads. Reverted; worth a Rune-side look (`runtime/commit/apply.rs`
  `cut = instant || tx.unprompted`).
- Not taken this round: a one-surface sheet↔pill morph needs that first.

## Feature 15: Return sends from Review, copy what was sent

- Changed: on the Review page ("Before you send") Return sends, like ⌘↵, and the lede says
  so; an expanded Sent row (rail footer or idle Recent) has **Copy what was sent**, which
  copies each question with its answer and note as plain text. Tests: the arrows test now
  ends with Return sending from Review; `copying_a_sent_row_keeps_it_open` checks the chip's
  press doesn't fold the row.
- Shots: `shots/f15/review-light.png`, `shots/f15/idle-dark.png`.

## UX 16: accessible names for every text field

- Seen (both first-timer passes): note, reason, "something else", chat and filter fields were
  anonymous to accessibility tools.
- Changed: each field has a name — "Note for Auth method", "Why send Auth method back", "Your
  own answer", "Message to the assistant", "Filter waiting calls".
- Checked live: the names are set, but this Rune build still exposes the field to the macOS
  accessibility tree as an unnamed `group` with no children (`agent-desktop snapshot`), so
  the gap is upstream; listed under Known gaps in the README.

## UX 17: fold, undo and arrive read as one object (UX 15 solved)

- Found: Rune plays a presence transition on the *root* of a subtree that mounts or unmounts;
  mine sat one level down (`idle` inside `idle-wrap`, the pill inside `toast-row`, nothing on
  the `body` row), so the swap between the sheet and the idle screen had no timing of its own.
  The drawers worked because their panel is the root.
- Changed: the transitions moved to those roots, with timed curves —
  - `body` (the sheet side): leaves in 0.12 s ease-out, so the words go at once and only the
    surface flies on into the pill; enters over 0.32 s ease-in, so on undo or arrival the
    content lands with its surface instead of ahead of it;
  - `idle-wrap`: enters over 0.45 s ease-in (Listening appears once the fold has cleared it),
    leaves in 0.08 s;
  - `toast-row`: the pill's words fade in over 0.28 s as the surface lands; a replaced pill
    leaves in 0.1 s.
- Shots: before `shots/ux15/before/{fold,undo,arrive}.png`; after
  `shots/ux15/{fold,undo,arrive}-after.png` (50 ms frames).

## UX 18: responsive sweep (640×460, 800×600, 1440×900)

- Seen (`shots/ux18/before/`, 23 shots): at 640 pt with Discuss open the call header
  collapsed to "· atlas-api ⑂ #7f3a9" with no title at all, and the clock covered the id; at
  800 pt the title truncated to "Redesign the on…" to make room for repo, branch and id; the
  cramped bar's status read "1 of…".
- Changed: the header puts the title first and lets the rest give way — branch and id show
  only on a wide sheet, the repo hides on a cramped one, and a cramped title wraps to two
  lines; a cramped bar shows "1/2".
- Shots: `shots/ux18/{chat,crowd,multi,one}-{640x460,800x600}.png`,
  `shots/ux18/crowd-640x460-dark.png`, `shots/ux18/one-1440x900.png`.

## Final (release)

- 33 rounds after the base: 15 feature and 18 UX rounds (UX 15 was an audit that UX 17 then
  fixed). `cargo test`: 12 pass, 1 ignored (`real_claude`, passes against the real
  `claude -p`).
- Release: `./run.sh --bundle`, then `open -n "dist/Huddle Rune.app"`: it launches with three
  sample calls at ~0.7 % CPU (`shots/final/open-smoke.png`). End to end over the socket:
  `huddle-send … 1` answered in the app, reply JSON checked (`kind: answer`, one pick, three
  explicit skips).
- Final shots: `shots/final/{one,chat,idle,undo}-{light,dark}.png`.

# Polish round

## A: preview hover (popup-size window)

- Saw: in a ~720 pt window the preview opened inline under a card on hover and never closed, because
  hover set the keyboard focus and un-hover never cleared it; later options were pushed down away from
  the pointer.
- Changed: hover no longer touches focus when the preview is inline. The hovered option's preview floats
  under (or over, when there is no room) its row as an inert, clipped popover: nothing reflows and the
  pointer goes through it, so moving down the list never makes it jump. It closes on leave. An inline
  preview now needs deliberate focus (Up/Down, a pick, or Apply suggestion); the default first-option
  focus no longer opens one. Beside the options (wide) the pane still follows the pointer, since it
  moves nothing. Test `hover_previews_float_and_close_without_moving_rows`.
- Shots: `shots/polish/A-{on1,on2,off}.png` (720x560, script `scripts/hover.json`).

## B: options without previews

- Saw: a call with previews on any question kept an empty preview pane (with "No previews for this
  question") on the questions that had none.
- Changed: the pane exists only for a question whose options have previews; a question without them is a
  plain compact list (tighter rows, 6 pt gaps). In the narrow layout an option that has a preview carries
  a quiet "Preview" tag so the hover popover is discoverable. Test
  `a_question_without_previews_has_no_preview_pane`.
- Shots: `shots/polish/B-{ledger,multi}-{720,1280}.png`.

## C: discussion always open

- Saw: the discussion toggled open and shut (titlebar button, `/` toggle, close button, Esc), so by default
  the answer sheet had the whole window and the chat was an afterthought.
- Changed: no `chat_open` state, toggle, close button or Discuss titlebar button. The side chat is part of
  every call's layout; `/` and ⌘/ (menu "Focus Discussion") put the caret in its box, Esc only leaves a field
  or closes a drawer. Its width is 30 % of the window, 280–400 pt. Below 1000 pt the inbox rail becomes a
  76 pt strip (ring, answered count, tooltip with the name) so the sheet keeps room at 720 pt; below 720 pt
  of window the sheet is the existing compact layout. Minimum window is now 720 x 480. Auto-advance after a
  key pick no longer waits for a closed chat (it is never closed). Empty state: a spark badge, what the
  assistant knows, and the three starter prompts. The idle screen (no call selected) has no chat: there is
  nothing to discuss. Test `the_discussion_is_always_open_even_in_a_popup_window`.
- Shots: `shots/polish/C-{one,multi,chat}-{720,1280}.png`.

## E: themes

- Saw: one violet-on-warm-paper look, tied to the system light/dark switch; every colour a Rust literal.
- Changed: `Look` is now resolved from a `Theme` (named colour tokens, JSON). Built-ins are
  `themes/{paper-blue,paper-orange,dark}.json` (Dark is the old dark look, token for token). User themes are
  JSON files in `$HUDDLE_HOME/next-themes/`, no recompile; only bg, card, ink and accent are required, the rest
  derive. The default is Paper Blue (white surfaces, `#2563EB`, slate greys); Paper Orange uses `#C2410C` because
  brighter oranges fail 4.5:1 with white text. Switcher: palette button in the title bar (lists all themes, user
  ones included), Theme menu, ⌘⇧T Next Theme, `--look NAME`; persisted as `theme` in next-prefs.json (core
  `Prefs`, old files default to Paper Blue). The theme no longer follows the system appearance.
- Contrast: a unit test checks every built-in for 4.5:1 on all the surfaces text sits on (hover/selected tint,
  preview, chat bubble, undo pill, status colours). It failed at first on red/amber text (fixed by darkening them in
  the light themes and lightening in Dark). Looked at the selected, preview, chat bubble, modal, undo pill, idle
  and help states in Paper Blue; chat+selected+preview in Orange and Dark.
- Tests: `colours_parse`, `a_minimal_theme_derives_the_rest`, `user_themes_drop_in_and_bad_ones_are_reported`,
  `built_in_themes_meet_aa_contrast`, `the_theme_switches_and_changes_the_look`.
- Shots: `shots/polish/E-*.png`.

## F: text, scroll, live handover

- Text fields (chat box, Something else, note, reason) are one widget (`rune-kit` TextArea/TextInput over
  `rune-edit`), so I drove the chat box with real key events and kept the checks as tests:
  ⌥← and ⇧⌥← (word move/select), ⌘A, ⌘←/→, ⌥⌫, ⌘⌫, ⌘Z / ⌘⇧Z, é + emoji + CJK typing and backspace (one
  character at a time), ⇧↵ (newline, not a send), double-click (word) and triple-click (line). All were already
  right; no field code changed. Not driven in headless: the system clipboard (⌘C/⌘X/⌘V), IME composition and
  dragging a selection by mouse, since they need the OS. The text lives in app state, so a resize or a view
  rebuild never loses it. The chat and note boxes reveal the caret when focused and grow to 6 lines, then scroll.
- Scroll: the thread already followed its bottom while streaming (`stick_bottom`) and held still once you
  scrolled up, but nothing told you there was more below. A "Jump to latest" pill (reads "New replies" while the
  assistant is answering) now appears when the thread is scrolled away and flies you back. Tables and code in
  replies already scroll sideways (`scroll_wide`). Test `a_long_thread_follows_its_bottom_until_you_scroll_up`.
- Live handover:
  - `--live` with the socket taken no longer exits with a line on stderr (invisible from Finder or `open`): the
    window shows "Not listening yet", the taken socket and a Retry button, which takes the socket once the other
    app is gone. Tests: `a_taken_live_socket_is_explained_with_retry_and_retry_takes_it`.
  - Quit with calls waiting asks first ("Quit anyway" / "Keep open"); hooks are released by closing their
    connections, so agents fall back to Claude Code's dialog and never hang. Test
    `quit_asks_when_calls_wait_then_releases_them_and_the_socket` (a real socket client sees a clean close).
  - The app removes the socket file it bound on quit, and SIGTERM/SIGINT/SIGHUP take the same path. Checked on the
    real binary with a temp `HUDDLE_HOME`: `--live` listened, SIGTERM exited it in under 3 s and the file was
    gone; with a stand-in listener holding `gui.sock` it stayed up showing the refusal, SIGTERM exited it and the
    other listener's file was untouched.
- Shots: `shots/polish/F-{blocked,quit}.png`.

# Polish round 2

## 1: the highlighted tab is the question shown

- Saw: at ~720 pt, after a click pick (or a key pick of an option with a preview) the header showed Q1 with a
  green check while the Q2 tab wore an accent ring and tint. Cause: not `qi` — the "nudge" invitation to the next
  step was drawn exactly like a selected chip, so two tabs looked highlighted.
- Changed: only the current chip is ever tinted or ringed; the next chip gets a small accent arrow (`next-hint`).
  Test `the_highlighted_tab_is_always_the_question_shown` checks, at every frame of a click pick, the auto-advance
  delay, Right/Left/Tab/Shift-Tab, Review and tab clicks, at 720 and 1280 pt, that the puck sits in the shown
  question's tab and no second highlight exists.
- Shots: `shots/polish2/1-tab-{light,dark}.png`.

## 2: preview dock

- Saw: in the narrow single column the hover preview floated under the row (covering the options being moved
  across) and keyboard focus pushed an inline preview into the list, moving options.
- Changed: a question with previews and no room beside the options gets a **preview dock**: a fixed-height panel
  (20 % of the window, 100-210 pt) pinned just above the answer bar, titled "Preview of <option>". It shows the
  hovered option, else the keyboard-focused one, else the first pick; content cross-fades (blur replace) in place.
  The popover, the inline preview and the `deliberate` focus flag are gone; keyboard moves clear hover. Hovering an
  option without a preview leaves the dock as it was, and pointer-leave lets go only after 150 ms (`hover_off`),
  so crossing the gap between rows never blinks. Questions without previews reserve nothing; the sheet's top
  spacing tightens when a dock is shown. Wide layouts keep the beside pane.
- Cost: at 720x560 the list viewport is small (about one and a half options) because the sheet is only ~400 pt wide;
  the list scrolls, the dock does not.
- Tests: `hover_previews_show_in_a_fixed_dock_and_move_nothing` (real pointer moves down through the gap at 720x900 and
  1000x700: every option, the dock and the bar keep their rects each frame; the shown option never blinks),
  `the_dock_is_only_reserved_for_questions_with_previews`.
- Shots: `shots/polish2/2-dock-720x{560,700}-{light,dark}.png`, `2-beside-1440x900-light.png`. (560 pt wide is below the
  720 pt minimum window, so 720x560 and 720x700 stand in.)

## 3: one send-back entry

- Saw: "Send Qn back" under every question, plus a second "Send back…" in the footer, so three places for one action.
- Changed: like the Swift app (its header carries "Send back…" beside the clock), one **Send back…** button sits in the
  sticky header next to the countdown, on every question and on Review (icon only when the sheet is cramped).
  It opens the existing form on the question on screen. The per-question chip is gone. The bar has a single action:
  Submit or Skip, which reads **Send back** (primary, ⌘↵) once a question carries a written reason. ⌘⇧↵ and the Call menu
  item are unchanged. Test `one_send_back_entry_sits_in_the_header_on_every_question_and_review`.
- Shots: `shots/polish2/3-back-*.png`.

## 4: clear answer

- Swift has a "Clear answer" link and Space on a picked single choice un-picks it; Rune had neither.
- Added: `clear_answer` (picks, "Something else" text, pending auto-advance, nudge) with a **Clear answer** chip beside
  "Pick one" that only exists while the question has a pick or typed text, bare Backspace/Delete, Space on the picked
  single choice, and a Call menu item "Clear Answer". Focus stays on the option that was picked. Listed in the help sheet
  and README. Not undoable (a re-pick is one key). Test `clear_answer_unpicks_and_clears_other_text`.
- Shots: `shots/polish2/4-*.png`.

## 5: parity with the Swift app

- Read all of `gui/App`, `Shared/Wire.swift`, `Hook/`, README and the 35-commit log; `PARITY.md` has the table (feature,
  Swift, Rune, status, decision).
- Ported: menu bar item (count, call list, Open, Quit; `rune::Tray`, template H mark), Glass arrival sound, Copy and
  Add to note on assistant replies, Down from the last option into the note and Up back, reaping orphaned
  assistant processes at start (`huddle_core::agent::reap_stale`), "applies from your next message" in the model menu, and
  window size and place memory (`next-window.json`, dropped if the spot is off-screen).
- Skipped, with reasons in the table: pasted images and paste chips (no image clipboard in Rune, no attachment path in core),
  resizable/collapsible panes and zoom (conflicts with the always-open discussion), close-hides-window (would let a closed
  window keep `--live` silently listening), the setup CLI and hook auto-start (the Swift hook is reused).
- Shots: `shots/parity/*.png`.
