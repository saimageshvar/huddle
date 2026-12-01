# Rounds

Screenshots live in the session scratchpad (paths below) and are regenerated with `tools/shot.sh`.
E2E passes use `tools/e2e.sh` (real socket + huddle-send, key presses into this app only).

## Base (00:44)

Verified through the socket with huddle-send, by keyboard only:
pick + next question + submit; something else (free text) + note; multi-select; send back with
reason (⌘⇧↵ twice → `reframe`); fake agent chat → Suggested tag → `a` applies → submit; real
`claude` chat streamed with tool line and PICK; cancel (kill huddle-send → "agent left" banner);
two concurrent calls; `.app` launched with `open` in `--live` against `HUDDLE_HOME=/tmp/hn-gpui`,
answered, ⌘Q quit, no `huddle [Hdl]` left behind. Real `~/.huddle/gui.sock` untouched (same inode).

## Feature round 1 — undo after submit

Saw: submit was instant and final; a mis-hit ⌘↵ sent a half-answered call to the agent.
Changed: submit and send back are held for 3 s in a dark "Sending answers · <call>" pill with a
draining accent bar and **Undo ⌘Z**; undo restores the call exactly where it was. The held answer is
flushed on quit, and a hook that drops during the grace period is reported as "already stopped".
E2E: `1 ⌘↵ ⌘Z → 2 ⌘↵` delivered both answers once. Shot: scratchpad/f1-pending.png

## UX round 1 — layout under the discussion, rings, quieter apply

Critique (orchestrator + advisor on scratchpad/r1/*): three columns squeezed options into towers
with clipped code; countdown rings read as empty outlines; the solid Apply bar competed with
Submit; dark markdown tables were near-black holes; the focus ring drew in pieces.
Changed: rail collapses to numbered rings (60 px) while the discussion is open, and the preview
stacks under the options when the centre is narrower than 860 px; rings show the fraction of an
hour left in accent (amber < 5 min, red when gone); Apply is a tinted hug-width button "Apply
OIDC with PKCE  A" and hovering it lights up the target card; `Theme::sync_base` after our
palette overrides so markdown tables/code follow it; focus = accent border + 3 px soft halo.
Shots: scratchpad/u1-chat-light.png, u1-chat-dark.png, u1-preview-light.png

## UX round 2 — honest states, one voice for "recommended", calmer send back

Critique (advisor): "0 of 1 answered · the rest go as skipped" beside a glowing Submit; completion
got no reward; "(Recommended)" repeated in card, preview header and next to "Suggested"; send-back
mode left options live with two focus indicators; disabled Send back still glowed lavender.
Changed: bottom bar says "Nothing answered yet" (Submit becomes an outline "Skip all"),
"1 of 2 answered · 1 will be skipped", or a green "Ready to send" with a one-shot halo pulse on
Submit; progress pills hidden for single-question calls. Labels drop "(Recommended)" for an
outline chip "Agent's pick"; the assistant's PICK shows "Assistant's pick" (accent), both →
"Both pick this". Preview header is just "Preview". Send back dims and freezes the options, new
placeholder "What should the agent ask instead?", helper "Your answers to the other questions are
kept.", disabled primaries are neutral with no glow.
Shots: scratchpad/u2-review-light.png, u2-sendback-dark.png, u2-single-light.png

## Feature round 2 — keyboard sheet, quick replies

Saw: shortcuts were only discoverable through keycaps and the palette; a follow-up in chat meant
typing the same three questions every time.
Changed: `?` (or the palette's "Keyboard shortcuts") opens a two-column cheat sheet grouped
Answer / Send / Move / Write / View; esc or a click closes it. Once a thread has a reply, three
quick-reply chips sit above the composer: "Explain options", "Your pick?", "Draft a note"
(sends `/note`). "/note" moved out of the placeholder into the hint row.
Shots: scratchpad/f2-help.png, f2-chips.png

## UX round 3 — palette structure, rail names

Critique (advisor): a 75 px group gutter on every palette row cost width and truncated details;
the list ended abruptly with no hint of more; picked options carried two ticks; "ledger-core ·
ledger-core" repeated in title bar and rail; the selected rail row lost its ⌘ keycap.
Changed: group names are header rows above each run (rows start at the icon now, the selected row
keeps scrolling into view by child index); a 22 px fade at the bottom of the list; one tick only
(option rows show a filled check icon instead); footer shows the live count ("24 actions").
The repo crumb is dropped when it is the call's title and the rail shows the branch instead; the
selected row keeps its ⌘n keycap at 50%.
Shot: scratchpad/u3-palette-dark.png

## UX round 4 — idle that costs nothing, fewer keystrokes

Saw: the idle "breathing" ring repeated forever (5–9 % CPU at idle); the idle screen led with the
socket path in a bordered chip; picking a single-choice option left you parked on it; the
"Suggested" shimmer looped forever while you read.
Changed: a radar ring sweeps out once every 10 s and only while the window is in front (measured
0–6 % active, 0 in background); the 1 s ticker no longer repaints when there are no calls. Copy:
"All quiet" / "Questions from your agents land here. They wait while you answer.", the socket is
a quiet mono line "demo · <path>" with a status dot, the bottom hint teaches `?`. A single-choice
pick auto-advances to the next unanswered question after 380 ms; any other key cancels it. The
suggestion border pulses three times, then rests.
E2E: `1 (wait) 2 ⌘↵` answers both questions. Shot: scratchpad/u4-idle.png

## Feature round 3 — the inbox at scale (depth pass)

Depth pass (`tools/depth.sh`: 7 calls incl. one expiring in 20 s, 820×640 window): the rail did
not scroll past ~6 calls; the 256 px rail ate a third of a narrow window; with the discussion open
Submit was clipped off the bottom bar; starter prompts overflowed. Expiry behaved: the hook got
"cancelled" the moment the call expired (core 7cc2fd1), the rest on quit.
Changed: the rail scrolls and has "Clear n ended" (also in ⌘K) that files expired/cancelled calls
into Recently; under 1000 px the rail is always the 60 px ring column; the discussion is 340 px
under 1100 px; the bottom bar's status text truncates before any button does; starters and the
hint row truncate. Auto-advance now only follows number-key picks on options with no preview while
the discussion is closed; otherwise the next stepper chip pulses (orchestrator note).
Shots: scratchpad/d-narrow.png, d-narrow-chat.png, d-expired.png

## UX round 5 — second critique (scratchpad/r2/*) + chat depth pass

Chat depth (`tools/chat-depth.sh`, real claude haiku): long table reply streams, ⌘. stops it
("(stopped)"), a follow-up resumes the same conversation and its PICK lights "Both pick this".
With a bogus model the error ran off the panel and pushed Retry out of view.
Critique: literal backticks in the question title; "(Recommended)" still in palette rows; the
focus halo drew as a square band behind rounded cards and doubled up with text-field focus in
send back; option column jumped from 414 to 732 px between questions; the 4-minute call was the
faintest thing on screen; "/note" hint had no keycap; the "Something else" glyph was a scribble.
Changed: `code` spans in titles render tinted without backticks; palette rows use the clean label
and say "Agent's pick" in the detail; focus is a 2 px accent border (no halo) and is hidden while
sending back; option column capped at 600 px without a preview; rings under 5 min get an amber
track and the rail says "4 min left"; `/note` keycap; ellipsis icon for Something else; the note
trigger aligns with the card edge; the chat error wraps with "Try again" and, for model errors,
"Change model" (opens ⌘K on "model"); unknown model ids show as-is in the header.
Shots: scratchpad/u5-single-light.png, u5-preview-dark.png, chat-haiku-*.png, chat-nosuchmodel-streaming.png

## Feature round 4 — room to read, colour in code, calmer focus

Saw (chat depth + orchestrator): a wide markdown table in a 400 px discussion wrapped every cell
into towers; code in previews and replies was monochrome next to the Rune build; short calls left
the lower third of the centre empty; a resting mouse pointer stole keyboard focus and blanked the
preview ("Move to an option…").
Changed: the discussion has a drag handle on its left edge (accent line while dragging, double-click
resets; clamped so the centre keeps 480 px); tree-sitter colouring (ts/js/tsx/rust/sql/python/bash/
toml/go/yaml) in preview code blocks — cached per block so the 1 s tick never re-parses — and in
chat markdown via gpui-component's highlighter; diff blocks keep their own +/- tint. The question
block sits slightly above centre when short and still scrolls when tall. Hover previews an option
without moving keyboard focus; an option with no preview says so by name. Submit reads
"Submit 1 of 4" until every question is answered.
Shots: scratchpad/f4-wide-chat.png (after a real headed drag), f4-chat-dark.png, f4-single-light.png,
f4c-chat.png, f4-chat-light.png

## UX round 6 — first-time-user live pass (agent-desktop against the .app)

A separate agent drove `dist/Huddle GPUI.app` as a newcomer, keys only plus screenshots
(scratchpad/ux-pass/*). Worst finding: ⌘↵ on an untouched call silently skipped it ("Sending
answers") and the 3 s undo was missed, so a double-tap after one submit skipped the next call.
Also: send-back copy didn't say whether other answers go along; the centred question jumped
height between questions and the option column changed width; ⌘n numbers renumbered when a call
left; ⌘K offered Apply with no suggestion and Submit mid send-back; "hist" fuzzy-matched
everything; Apply on a multi-select credited the assistant with the user's own picks; untitled
calls showed the repo twice.
Changed: ⌘↵ with nothing answered only explains ("Nothing answered yet. Pick an option, or choose
Skip all."); Skip all is an explicit button/palette action and its pill says "Skipping"; undo grace
5 s, pill wider; send back says "Your 2 other answers go along so the agent keeps them."; the
question is pinned to the top again and the two-column layout is decided per call; calls keep a
stable ⌘n for life; palette hides Apply without a pending suggestion, shows Send back now/Cancel
while sending back, and matches only contiguous runs or word starts; Apply says "Added …" /
"Picked …" / "Already selected: …"; untitled calls are titled "<first header> · <repo>";
compact-rail rings have tooltips.
E2E: empty ⌘↵ blocked then `1 ⌘↵` sent; multi-select `→ 1 3 → 2 ⌘↵` sent with 2 skipped.
Shots: scratchpad/u6-multi.png, u6-blocked.png

## Feature round 5 — arrival and navigation motion

Saw: switching calls (⌘n) or questions (←/→) swapped the whole centre in one frame, so the eye
had nothing to follow; a call landing on the idle screen just appeared.
Changed: the question block settles in over 220 ms (opacity 0.35→1, 10 px drift) keyed by
call+question, so arrivals, ⌘n jumps and ←/→ all read as movement; one-shot, no idle frames. The
rail card's arrival glow (1.4 s) stays.

## UX round 7 — third critique (scratchpad/r3/*, scored 7/10)

Critique: two palette rows highlighted at once (keyboard + hover) and chevrons read as submenus;
with the discussion open the stacked preview ran under the bottom bar and sliced text; light SQL
comments were the loudest line; note/chat inputs looked recessed and inert; the rail never showed
"ready"; ⌘n chips truncated titles; send-back had an indigo ring inside an amber card, a checkbox in
a mode you chose, duplicate helper copy and an undimmed preview; an empty bordered card announced
"no previews"; "Submit 1 of 4" looked as safe as a full submit; inline code looked like a link.
Changed: palette selection follows the mouse (one highlight), option rows show radio glyphs, Skip
all an arrow; stacked preview capped at 300 px with its own scroll and a 24 px fade above the
bottom bar; comments muted italic in both themes; inputs sit on white (component background =
surface); rail count turns green with a check at n/n; ⌘n chips appear only while ⌘ is held (the
"hold ⌘ to reveal" idea); send back drops the checkbox for single-question calls, drops the footer
copy and dims the preview; no preview card for questions without previews (layout width still
per call); partial Submit is tinted and goes solid only when everything is answered, with the
skip count in amber; inline code is neutral; the model chip says "Sonnet 5.5" (effort in its
tooltip); idle shows "Listening · demo" with the socket path on hover.
Shots: scratchpad/r4/*.png

## Feature round 6 — use the agent's picks

Saw: most calls carry options the agent itself marked "(Recommended)"; accepting them meant a key
per question. Changed: ⇧A (also ⌘K "Use the agent's picks (n unanswered)" and a quiet bottom-bar
link "Use agent's picks (2) ⇧A" while any are left) fills every unanswered question with its
agent's pick and says how many it filled; answered questions are never overwritten. The tinted
partial Submit is now built from the secondary style so its keycaps stay legible.
E2E: `⇧A ⌘↵` sent the recommended answer and skipped the question without one.
Shots: scratchpad/f6-agentpicks.png, f6-preview.png

## UX round 8 — the discussion footer and very wide windows

Saw (critique r3 + 1800 px check): the discussion footer stacked chips, composer and a hint row
even when you were not typing; on wide windows the question and cards stretched edge to edge.
Changed: the hint row (↵ send · esc · /note) shows only while the composer has focus (Focus/Blur
repaint), Stop shows while a reply streams; the stepper and question block cap at 1480 px and
centre. Shots: scratchpad/u8-chat-dark.png, u8-wide.png

## UX round 9 — fourth critique (scratchpad/r5/*, scored 7.5/10)

Critique: no stable primary action — with nothing answered the right slot held "Skip all" and
the fastest path ("Use agent's pick") was the weakest control; the discussion composer rule sat
50 px above the main footer rule; "Answered" said five ways; light-theme keywords pure blue;
an unexplained glyph on discussed tabs. Bolder idea: the deadline as a fuse.
Changed: one fixed right-hand slot — "Use agent's pick(s) ⇧A" (tinted) while nothing is answered
and the agent marked picks, otherwise Submit (disabled at 0, tinted at n of m, solid when ready);
Skip / Skip all is a quiet text button and only shows at 0 answered; the composer row is 64 px
with its rule aligned to the footer, quick replies and Stop moved to the end of the thread; the
"✓ Answered" line, footer pills and rail check are gone (tab checks + green n/n remain); keywords
indigo in light; the discussed glyph has a tooltip; Agent's pick chip gets the star. **Fuse**: a
2 px line along the title bar's bottom edge shows the selected call's share of the hour left
(indigo, amber under 5 min).

## UX round 10 — second newcomer pass, mouse-heavy (scratchpad/ux-pass2/*)

Findings: the note and send-back box were pushed under the footer by the stacked preview; the toast
centred on the whole window straddled the discussion divider and was a cream slab in dark mode;
"3 will be skip…" truncated; Apply showed no lasting state; the first card's focus border looked
like a selection on every new question; the palette stayed full height for one result, said
"1 actions" and offered "Hide the discussion" on the empty screen; idle said "2 calls answered"
above three rows. (Their missed 5 s undo is by design: once sent, the hook has the answer.)
Changed: stacked layout puts note/send back above the preview; toasts and the sending pill centre
over the main column, dark mode uses a raised surface; "· 3 skipped"; Apply becomes "✓ Applied …"
once its options are picked; the focus border only appears after keyboard navigation and is
fainter on unpicked cards; the palette list sizes to its results (max 372 px), says "1 action",
hides discussion actions with no call; idle counts every handled call.
E2E: multi-select by keyboard sent with 2 skipped. Shots: scratchpad/r6/*.png

## UX round 11 — orchestrator correction to UX9

Pushback: making "Use agent's pick" the primary while nothing is answered nudges the user to
accept what the asking agent wanted without reading — the opposite of Huddle's purpose.
Changed: Submit is always the fixed right-hand primary (disabled at 0, tinted at n of m, solid
when ready); "Agent's pick(s) ⇧A" is a quiet text link that exists only while some unanswered
question has a "(Recommended)" option (also ⇧A and ⌘K). Shot: scratchpad/u11-single.png

## Feature round 7 — correctness review (independent reviewer, static read of src/)

Found and fixed: (1) closing the window during the 5 s grace dropped the held answer — now the
view's release flushes it (verified: submit, click the close button, huddle-send received the
answer); (2) Apply / `A` could apply another question's older pick — now this question's latest
unapplied pick first; (3) a request with no questions panicked the app — it is now closed so the
hook falls back to Claude Code's dialog; (4) side-agent events for a call in the undo grace were
dropped, so Undo restored a stuck "thinking" thread — they now reach the held call; plus a failed
send is recorded as Cancelled not Answered, `key_pick` cannot leak on an empty inbox, palette
Enter follows the clamped selection, and the help sheet/README say 5 s.
Reviewer confirmed clean: one reply or close per call (incl. hook drop and second submit during
grace, ⌘Q), agent processes killed on end/quit, stale timers can't touch the wrong call, bare
keys gated on text focus, indices in bounds.

## UX round 12 — drafting depth pass (fake agent)

Ran: chat → ⌘K "draft the note" → note filled and marked "drafted" with Undo; send back → ⌘K
"draft" → reason drafted → ⌘⇧↵ delivered a `reframe` with the drafted reason.
Found: the palette panel stretched to full height with white space under its footer (flex
stretch); there was no palette action to draft the send-back reason; in send back, note actions
outranked the reason draft; the drafted-note header clipped "Undo".
Changed: palette aligns to the top of the scrim and sizes to its results; "Draft the reason from
the discussion" in the Send back group; note actions hidden while sending back; the drafted tag
says just "drafted". Shots: scratchpad/d-note-drafted.png, d-pal-draft.png, d-reason3.png

## Feature round 8 — remembers how you left it

Saw: every launch reset the discussion (closed, default width) and the theme to the system's,
undoing the drag-to-widen and ⌘⇧L choices. Changed: `$HUDDLE_HOME/next-gpui-ui.json` keeps
discussion open/width and the last ⌘⇧L theme (`--theme` still wins; `--shot` ignores it). Verified:
open discussion + switch to light, quit, relaunch → restored. Shot: scratchpad/f8-restored.png

## Perf round — streaming cost

Earlier I reported 21–28 % CPU while a reply streamed; that sample started ~1 s after launch and
was mostly start-up (runtime Metal shader compilation, font loading) — `sample` showed the main
thread idle in all but 4 of 836 samples. Measured properly (launch, wait 5 s, then stream a fake
reply by keys): **0.2 % idle → 6–8 % while streaming → 0.7 % after**.
Changed anyway: streaming deltas repaint at most every 50 ms instead of per delta; the
still-streaming message renders code plain (tree-sitter only once the reply ends — the cache key
changed every delta, re-parsing and growing the cache); the highlight cache is capped; the caret
no longer pulses (a repeating animation re-renders the whole view every vsync); per-delta
note/reason sync skipped.

## UX round 13 — fifth critique (scratchpad/r7/*, 7.5/10; lever: one fixed grid)

Critique (Zed/Linear power-user lens): stepping to a question without previews stretched the
option column from 828 to 1464 px; "3 skipped" in amber reported a skip nobody made; two disabled
button idioms; numerals in the collapsed rail collided with tab and option numbers; the preview
didn't say which option it showed and the cursor looked like a selection; the deadline was said
up to five times and the indigo fuse read as a loading bar; the title-bar search field was a
second search box beside the palette.
Changed: two columns whenever the call has any preview (the right slot stays empty for questions
without one), so the grid never moves; status reads "1 of 4 answered · 3 left" in neutral grey;
disabled primaries use the ghost outline; collapsed rail shows rings only (numbers while ⌘ is
held, titles on hover); preview header "Preview · OIDC with PKCE"; the cursor is a neutral border
(2 px after keyboard use), indigo only means chosen; the title-bar countdown hides while the
expanded rail shows it; the fuse is neutral until under 10 minutes; the title-bar chip is a
compact "Actions ⌘K". Shots: scratchpad/r8/*.png

## UX round 14 — regression suite + focus twins from the Rune pass

`tools/regress.sh` now runs every keyboard flow through the real socket and prints PASS/FAIL:
pick+submit, something else+note, multi-select, send back with reason, chat+apply, two asks in
flight on one question (core c1b2913 routes each reply to its own bubble — verified on screen),
undo then resubmit, empty ⌘↵ blocked, keys alive after leaving send back, keys alive after hiding
the discussion. All pass (one undo run flaked on timing; waits lengthened).
Checked the orchestrator's twins from the Rune first-timer pass: the send-back Cancel button only
left the text field (a second press exited the mode) and hiding the discussion with its composer
focused left focus on a hidden input — either left bare keys dead. Now Cancel exits in one click
and both paths return focus to the options. Space can't hit a clicked button here (buttons aren't
focusable; Space is captured as "toggle focused option"). Same-titled calls show their short
session id in the rail.

## UX round 15 — keyboard power-user pass with the real assistant (scratchpad/ux-pass3/*)

A separate agent cleared all three calls keyboard-only with real claude (haiku): 106 / 66 / 58
keystrokes (mostly typed questions). Findings and fixes:
- `A` after a reply typed "a" into the composer → when a reply finishes and the composer is
  empty, focus returns to the options, so `A` applies at once (regress: no Esc needed).
- The reply showed a raw `PICK: Q1 1` line and a paragraph from the user's global CLAUDE.md →
  reported to core (now runs claude with `--setting-sources ""`; split_pick finds the last PICK
  line anywhere); the view also strips any PICK line as a guard.
- Wide code lines in the discussion were cut off → discussion code wraps (previews keep no-wrap +
  sideways scroll, per the plan).
- A literal `**What` flashed while streaming → an unclosed `**` / `` ` `` in the last line is held
  back until it closes.
- A stale stepper outline after → → the nudge only paints while it plays and clears on navigation.
- ⌘K listed "Send back for rewording" under Answer → its own group; help sheet says "A: apply the
  assistant's suggestion" vs "⇧A: use the asking agent's own picks".
Not taken: discussion chips by number keys; tables as stacked lists (the panel can be widened).
`tools/regress.sh` fixed (a `VAR=x func` prefix leaked FIX into later flows in sh) — 10/10 PASS.

## Feature round 9 — arrivals you notice

Saw (arrival capture): a second call landing while you work on the first only faintly outlined
its rail card for 1.4 s — easy to miss. Changed: a real arrival (not the preloaded demo calls)
toasts "New question · <title> ⌘2"; its rail card slides in 12 px with an accent wash fading over
2.2 s; until you open it the title is semibold with an accent dot. Dock bounce/badge unchanged.
Regress: 10/10. Shot: scratchpad/arrival2.png

## UX round 16 — data-loss twins (from the Rune pass)

Saw: (1) write a send-back reason for Q1, close the send-back UI, answer Q2, ⌘↵ → went out as a
plain answer with Q1 skipped and the reason dropped. (2) ⌘↵ ~12 s before the deadline → the call
expired inside the 5 s undo hold. Changed: while a written reason exists, ⌘↵ sends back and the
footer says "1 question will be sent back with your reason" with primary "Send back ⌘↵" and
"Edit reason…"; ⌘K "Discard the send-back reason" is the explicit way out. Within grace + 2 s of
the deadline the reply goes at once, no undo. ⌘n numbers are stable and shown in the rail; there
is no filter field, so the Rune filter twin does not apply.
Regress: 11/11 (new: reason kept after closing UI). Shot: scratchpad/twin1.png

## Wrap-up (02:20)

Stopped early at the orchestrator's request (usage window). Totals: base + 9 feature rounds + 16 UX
rounds + 1 perf round. `tools/regress.sh`: 11/11 PASS. Release bundle rebuilt and smoke-opened.
Committed screenshots: `shots/{preview,chat,palette,sendback}-{light,dark}.png`.
