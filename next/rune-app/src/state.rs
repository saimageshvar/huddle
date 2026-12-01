//! App state around huddle-core's `Call`: per-call UI (focus, text fields, drawers), the inbox,
//! the sent log, toasts, keyboard routing and the once-a-second tick.

use huddle_core::{AgentEvent, Call, CallState, ChatMsg, Notice, Pick, Prefs, Replier, Request, MODELS, EFFORTS};
use rune::{AppHandle, Key, KeyEvent, TextEdit, Tx};
use std::sync::Arc;
use std::time::{Duration, SystemTime};

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Mode { Demo, Live }

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Drawer { None, Note }

pub struct Ui {
    pub id: u64,
    pub wire: Option<u64>,
    pub call: Call,
    pub qi: usize,
    /// Keyboard/preview focus per question: an option index, or `options.len()` for "Something else".
    pub focus: Vec<usize>,
    /// The option under the pointer: the preview dock shows it instead of the focused one.
    pub hover: Option<(usize, usize)>,
    /// Clock time the pointer's departure from `hover` takes effect; crossing the gap between rows never blinks the dock.
    pub hover_off: Option<f64>,
    pub note: Vec<TextEdit>,
    pub other: Vec<TextEdit>,
    pub chat: Vec<TextEdit>,
    pub reason: Vec<TextEdit>,
    pub drawer: Drawer,
    pub unread: Vec<bool>,
    pub seen: bool,
    /// Clock time the call stopped being answerable.
    pub closed_at: Option<f64>,
    /// Showing the review page (multi-question calls) instead of a question.
    pub review: bool,
}

impl Ui {
    fn new(id: u64, wire: Option<u64>, call: Call) -> Ui {
        let n = call.request.questions.len();
        let e = |n| (0..n).map(|_| TextEdit::new("")).collect::<Vec<_>>();
        Ui { id, wire, call, qi: 0, focus: vec![0; n], hover: None, hover_off: None, note: e(n), other: e(n), chat: e(n), reason: e(n),
             drawer: Drawer::None, unread: vec![false; n], seen: false, closed_at: None, review: false }
    }
    pub fn n(&self) -> usize { self.call.request.questions.len() }
    pub fn opts(&self, qi: usize) -> usize { self.call.request.questions[qi].options.len() }
    /// The option the preview dock shows: the one under the pointer, else the keyboard focus, else the first pick,
    /// among those that have a preview.
    pub fn preview(&self, qi: usize) -> Option<(usize, &str)> {
        let q = &self.call.request.questions[qi];
        let has = |o: usize| q.options.get(o).and_then(|o| o.preview.as_deref()).filter(|p| !p.trim().is_empty()).map(|p| (o, p));
        self.hover.filter(|h| h.0 == qi).and_then(|h| has(h.1))
            .or_else(|| has(self.focus[qi]))
            .or_else(|| self.call.q[qi].picked.iter().find_map(|&o| has(o)))
    }
    pub fn any_preview(&self, qi: usize) -> bool {
        self.call.request.questions[qi].options.iter().any(|o| o.preview.as_deref().is_some_and(|p| !p.trim().is_empty()))
    }
    pub fn suggested(&self, qi: usize) -> Option<&Pick> {
        self.call.threads.iter().flatten().rev().filter_map(|m| m.pick.as_ref()).find(|p| p.q == qi)
    }
}

#[derive(Clone, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub enum Outcome { Answered, SentBack, Cancelled, Expired }

#[derive(serde::Serialize, serde::Deserialize)]
pub struct Sent {
    pub id: u64,
    pub title: String,
    pub repo: String,
    pub summary: String,
    pub outcome: Outcome,
    pub at: SystemTime,
    /// (question header, answer, note) per question, for the history view.
    pub lines: Vec<(String, String, String)>,
}

pub struct Toast { pub id: u64, pub text: String, pub detail: String, pub good: bool, pub until: f64, pub undo: bool }

/// Seconds between Submit and the reply leaving, so a slip can be undone.
pub const GRACE: f64 = 5.0;
/// Seconds an expired call stays on screen before it moves to history.
pub const EXPIRED_LINGER: f64 = 10.0;
/// The inbox filter appears from this many waiting calls.
pub const FILTER_FROM: usize = 6;

pub struct Pending { pub ui: Ui, pub back: bool, pub at: f64, pub index: usize }

pub struct Huddle {
    pub mode: Mode,
    pub calls: Vec<Ui>,
    pub sel: Option<u64>,
    pub sent: Vec<Sent>,
    pub prefs: Prefs,
    pub picker_open: bool,
    pub theme_open: bool,
    /// The discussion thread on screen is scrolled up away from its newest message.
    pub thread_away: bool,
    /// `--live` could not take the socket (another app answers there): the message shown with Retry.
    pub live_blocked: Option<String>,
    /// The socket file this app bound, removed again on quit.
    pub socket_owned: Option<std::path::PathBuf>,
    /// A quit was asked for while calls wait; the window asks before dropping them.
    pub quit_confirm: bool,
    /// The send-back form (a modal sheet listing every question of the selected call) is open.
    pub back_open: bool,
    pub toast: Option<Toast>,
    pub handle: Option<AppHandle<Huddle>>,
    pub socket: String,
    pub listen_err: Option<String>,
    pub scratch: TextEdit,
    /// Inbox filter, shown once the rail gets long.
    pub filter: TextEdit,
    pub clock: f64,
    pub last_tick: f64,
    pub icon: bool,
    pub pending: Option<Pending>,
    pub help_open: bool,
    /// Write the Sent history to disk (real windows only; headless runs and tests never touch it).
    pub persist: bool,
    pub open_sent: Option<u64>,
    /// Headless scenes only: a demo call lands at this clock time.
    pub inject_at: Option<f64>,
    /// A Submit at zero answers was explained; a second one before this clock time skips all.
    pub skip_armed: Option<f64>,
    /// (call, question, clock time): step past that question unless the user already moved.
    pub advance_at: Option<(u64, usize, f64)>,
    /// (call, question) whose stepper chip invites the next step.
    pub nudge: Option<(u64, usize)>,
    pub next_id: u64,
}

impl Huddle {
    pub fn new(mode: Mode, prefs: Prefs) -> Huddle {
        Huddle { mode, calls: Vec::new(), sel: None, sent: Vec::new(), prefs, picker_open: false, theme_open: false, thread_away: false, live_blocked: None, socket_owned: None, quit_confirm: false, back_open: false,
                 toast: None, handle: None, socket: huddle_core::socket_path(mode == Mode::Live, "rune").display().to_string(),
                 listen_err: None, scratch: TextEdit::new(""), filter: TextEdit::new(""), clock: 0.0, last_tick: 0.0, icon: false, pending: None, help_open: false, persist: false, open_sent: None, inject_at: None, skip_armed: None, advance_at: None, nudge: None, next_id: 1 }
    }

    pub fn arrive(&mut self, request: Request, reply: Option<(u64, Replier)>) {
        let id = self.next_id;
        self.next_id += 1;
        let (wire, r) = match reply { Some((w, r)) => (Some(w), Some(r)), None => (None, None) };
        self.calls.push(Ui::new(id, wire, Call::new(id, request, r)));
        if self.sel.is_none() { self.sel = Some(id); }
    }

    pub fn arrival_signal(&mut self, _tx: &mut Tx) {
        crate::mac::bounce_and_badge(self.waiting());
        self.signal_dock();
    }

    pub fn dropped(&mut self, wire: u64) {
        if let Some(u) = self.calls.iter_mut().find(|u| u.wire == Some(wire)) { u.call.cancel(); }
        if let Some(p) = self.pending.as_mut().filter(|p| p.ui.wire == Some(wire)) { p.ui.call.cancel(); }
        self.signal_dock();
    }

    pub fn waiting(&self) -> usize { self.calls.iter().filter(|u| u.call.live()).count() }

    pub fn cur(&self) -> Option<&Ui> { self.sel.and_then(|id| self.calls.iter().find(|u| u.id == id)) }
    pub fn cur_mut(&mut self) -> Option<&mut Ui> { let id = self.sel?; self.calls.iter_mut().find(|u| u.id == id) }
    pub fn ui_mut(&mut self, id: u64) -> Option<&mut Ui> { self.calls.iter_mut().find(|u| u.id == id) }

    /// Text-field accessor for `on_edit`: a call's field, or a scratch edit once the call is gone.
    pub fn field(&mut self, id: u64, kind: Field, qi: usize) -> &mut TextEdit {
        let Some(i) = self.calls.iter().position(|u| u.id == id) else { return &mut self.scratch };
        let u = &mut self.calls[i];
        let v = match kind { Field::Note => &mut u.note, Field::Other => &mut u.other, Field::Chat => &mut u.chat, Field::Reason => &mut u.reason };
        if qi < v.len() { &mut v[qi] } else { &mut self.scratch }
    }

    /// Copies a field's text into the core's answer state after an edit.
    pub fn synced(&mut self, id: u64, kind: Field, qi: usize) {
        let Some(u) = self.ui_mut(id) else { return };
        match kind {
            Field::Note => { u.call.q[qi].note = u.note[qi].text.clone(); u.call.note_typed(qi); }
            Field::Other => {
                u.call.q[qi].other = u.other[qi].text.clone();
                let oi = u.call.other_index(qi);
                if !u.other[qi].text.trim().is_empty() && !u.call.q[qi].picked.contains(&oi) { u.call.select(qi, oi); }
            }
            Field::Reason => { u.call.q[qi].reason = u.reason[qi].text.clone(); u.call.q[qi].flagged = !u.call.q[qi].reason.trim().is_empty(); }
            Field::Chat => {}
        }
    }

    pub fn pick(&mut self, id: u64, qi: usize, oi: usize, tx: &mut Tx) { self.pick_with(id, qi, oi, false, tx) }

    /// `by_key`: a number key, Space or Return picked it (only those may move on by themselves).
    pub fn pick_with(&mut self, id: u64, qi: usize, oi: usize, by_key: bool, tx: &mut Tx) {
        let Some(u) = self.ui_mut(id) else { return };
        if !u.call.live() { return; }
        u.focus[qi] = oi;
        let other = oi == u.call.other_index(qi);
        let was = u.call.answered(qi);
        u.call.select(qi, oi);
        if other && u.call.q[qi].picked.contains(&oi) { u.other[qi].focused = true; tx.scroll_into_view(format!("opt-{oi}")); }
        // A first single-choice pick by key moves on once the puck lands, unless there is a preview
        // to read or a discussion open; otherwise the next stepper chip is nudged instead.
        if !other && !was && !u.call.multi(qi) && u.n() > 1 {
            let has_preview = u.call.request.questions[qi].options[oi].preview.as_deref().is_some_and(|p| !p.trim().is_empty());
            if by_key && !has_preview { self.advance_at = Some((id, qi, self.clock + 0.55)); }
            else { self.nudge = Some((id, qi + 1)); }
        }
    }

    /// Clears a question's pick(s) and its "Something else" text, so it counts as unanswered again.
    /// Focus stays where it was and a pending auto-advance is dropped.
    pub fn clear_answer(&mut self, id: u64, qi: usize) {
        if self.advance_at.is_some_and(|a| a.0 == id) { self.advance_at = None; }
        self.nudge = None;
        let Some(u) = self.ui_mut(id) else { return };
        if !u.call.live() { return; }
        u.call.clear(qi);
        u.other[qi].replace_text("");
        u.other[qi].focused = false;
    }

    fn ensure_sink(&mut self, id: u64) {
        let Some(h) = self.handle.clone() else { return };
        let Some(u) = self.ui_mut(id) else { return };
        u.call.set_agent_sink(Arc::new(move |req, ev| h.update(move |s, tx| s.agent_event(id, req, ev, tx))));
    }

    pub fn agent_event(&mut self, id: u64, req: u64, ev: AgentEvent, tx: &mut Tx) {
        let open = self.sel == Some(id);
        let cur_q = self.cur().map(|u| u.qi);
        // A call in its undo grace still hears its assistant, so Undo brings back a finished reply.
        let u = match self.calls.iter_mut().find(|u| u.id == id) {
            Some(u) => u,
            None => match self.pending.as_mut().filter(|p| p.ui.id == id) { Some(p) => &mut p.ui, None => return },
        };
        let notice = u.call.handle(req, ev);
        for qi in 0..u.n() {
            if u.note[qi].text != u.call.q[qi].note { u.note[qi].replace_text(u.call.q[qi].note.clone()); if !u.call.q[qi].note.is_empty() { u.drawer = Drawer::Note; } }
            if u.reason[qi].text != u.call.q[qi].reason { u.reason[qi].replace_text(u.call.q[qi].reason.clone()); u.call.q[qi].flagged = !u.call.q[qi].reason.trim().is_empty(); }
        }
        match notice {
            Some(Notice::Unread { q }) => {
                if !(open && cur_q == Some(q)) { u.unread[q] = true; }
                tx.scroll_to_bottom(format!("thread-{id}-{q}"));
            }
            Some(Notice::Info(t)) => self.say(&t, "", false),
            None => {}
        }
    }

    /// Appends an assistant reply to the question's note (the chat's "Add to note").
    pub fn add_to_note(&mut self, id: u64, qi: usize, text: &str) {
        let Some(u) = self.ui_mut(id) else { return };
        if !u.call.live() { return; }
        let joined = if u.note[qi].text.trim().is_empty() { text.to_string() } else { format!("{}\n{text}", u.note[qi].text.trim_end()) };
        u.note[qi].replace_text(joined);
        u.call.q[qi].note = u.note[qi].text.clone();
        u.call.note_typed(qi);
        u.drawer = Drawer::Note;
        self.say("Added to the note", "", true);
    }

    pub fn say(&mut self, text: &str, detail: &str, good: bool) {
        self.toast = Some(Toast { id: 0, text: text.into(), detail: detail.into(), good, until: self.clock + 2.8, undo: false });
    }

    pub fn send_chat(&mut self, id: u64, qi: usize, tx: &mut Tx) {
        self.ensure_sink(id);
        let (m, e) = (self.prefs.model.clone(), self.prefs.effort.clone());
        let Some(u) = self.ui_mut(id) else { return };
        // Core routes events to the thread's last live bubble, so one question asks one thing at a time.
        if u.call.threads[qi].last().is_some_and(|m| m.live) { return; }
        let text = std::mem::take(&mut u.chat[qi].text);
        u.chat[qi].replace_text("");
        u.call.send_chat(qi, &text, &m, &e);
        tx.scroll_to_bottom(format!("thread-{id}-{qi}"));
    }

    pub fn draft_note(&mut self, id: u64, qi: usize) {
        self.ensure_sink(id);
        let (m, e) = (self.prefs.model.clone(), self.prefs.effort.clone());
        if let Some(u) = self.ui_mut(id) { u.call.draft_note(qi, &m, &e); u.drawer = Drawer::Note; }
    }
    pub fn draft_reason(&mut self, id: u64, qi: usize) {
        self.ensure_sink(id);
        let (m, e) = (self.prefs.model.clone(), self.prefs.effort.clone());
        if let Some(u) = self.ui_mut(id) { u.call.draft_reason(qi, &m, &e); }
    }
    pub fn retry(&mut self, id: u64, qi: usize) {
        self.ensure_sink(id);
        let (m, e) = (self.prefs.model.clone(), self.prefs.effort.clone());
        if let Some(u) = self.ui_mut(id).filter(|u| u.call.live()) { u.call.retry(qi, &m, &e); }
    }

    pub fn apply(&mut self, id: u64, p: Pick) {
        if let Some(u) = self.ui_mut(id) {
            u.call.apply_pick(&p);
            u.qi = p.q;
            u.hover = None;
            if let Some(&o) = p.options.first() { u.focus[p.q] = o }
        }
    }

    pub fn set_named_theme(&mut self, name: &str) {
        if let Some(i) = crate::look::themes().0.iter().position(|t| t.name.eq_ignore_ascii_case(name)) { self.set_theme_index(i); }
    }

    pub fn set_theme_index(&mut self, i: usize) {
        if let Some(t) = crate::look::themes().0.get(i) { self.prefs.theme = t.name.clone(); if self.persist { self.prefs.save(); } }
    }

    /// Steps through the themes (`d` = ±1); the menu's Next / Previous Theme.
    pub fn step_theme(&mut self, d: isize) {
        let all = &crate::look::themes().0;
        let i = all.iter().position(|t| t.name.eq_ignore_ascii_case(&self.prefs.theme)).unwrap_or(0) as isize;
        self.set_theme_index((i + d).rem_euclid(all.len() as isize) as usize);
        let name = self.prefs.theme.clone();
        self.say(&name, "Theme", true);
    }

    pub fn set_model(&mut self, m: &str, e: &str) {
        self.prefs.model = m.into();
        self.prefs.effort = e.into();
        self.prefs.save();
    }

    /// Submit or send back the selected call; the call's card flies into the toast.
    pub fn finish(&mut self, back: bool, tx: &mut Tx) {
        let Some(u) = self.cur() else { return };
        if !u.call.live() { return; }
        // The form is the one place a send-back is composed: ⌘↵ in it sends, whatever shift says.
        if self.back_open {
            if u.call.send_back_response().is_none() {
                self.toast = Some(Toast { id: 0, text: "Write a reason first".into(), detail: "Say what is wrong with at least one question, or press Esc".into(), good: false, until: self.clock + 3.0, undo: false });
                return;
            }
            self.back_open = false;
            let back = true;
            return self.send_now(back, tx);
        }
        if back { self.open_back(None); return; }
        // A question that already carries a written reason makes a plain ⌘↵ mean Send back too;
        // a plain Submit would drop that reason.
        let back = u.call.send_back_response().is_some();
        self.send_now(back, tx)
    }

    /// Opens the send-back form, with the caret in the reason of `qi` (the question on screen by default).
    pub fn open_back(&mut self, qi: Option<usize>) {
        let Some(u) = self.cur_mut().filter(|u| u.call.live()) else { return };
        let qi = qi.unwrap_or(u.qi).min(u.n() - 1);
        for e in u.reason.iter_mut() { e.focused = false; }
        u.reason[qi].focused = true;
        self.back_open = true;
    }

    fn send_now(&mut self, back: bool, tx: &mut Tx) {
        let (armed, clock) = (self.skip_armed, self.clock);
        let Some(u) = self.cur_mut() else { return };
        if !u.call.live() { return; }
        // Nothing picked: the first Submit explains; a second one within 3 s means "skip them all".
        let untouched = u.call.answered_count() == 0;
        if !back && untouched && !armed.is_some_and(|t| clock < t) {
            self.skip_armed = Some(self.clock + 3.0);
            self.toast = Some(Toast { id: 0, text: "Nothing answered yet".into(), detail: "Pick an option, or press Skip all again to send them unanswered".into(), good: false, until: self.clock + 3.0, undo: false });
            return;
        }
        let id = u.id;
        let title = u.call.session_name();
        self.skip_armed = None;
        self.commit_pending();
        let Some(index) = self.calls.iter().position(|u| u.id == id) else { return };
        let ui = self.calls.remove(index);
        if self.sel == Some(id) { self.sel = self.calls.get(index).or(self.calls.last()).map(|u| u.id); self.rest_fields(); }
        // The sheet folds into the pill now; the reply goes out when the grace period ends.
        // Too close to the deadline for an undo window: the reply leaves at once.
        let tight = ui.call.remaining_secs() <= GRACE as i64 + 2;
        self.pending = Some(Pending { ui, back, at: if tight { self.clock } else { self.clock + GRACE }, index });
        let detail = if back {
            let u = &self.calls_or_pending(id);
            let flagged: Vec<String> = u.iter().flat_map(|u| (0..u.n()).filter(|&i| u.call.q[i].flagged && !u.call.q[i].reason.trim().is_empty()).map(|i| format!("Q{}", i + 1))).collect();
            let kept = u.iter().map(|u| (0..u.n()).filter(|&i| !u.call.q[i].flagged && u.call.answered(i)).count()).sum::<usize>();
            format!("{} back{}", flagged.join(", "), if kept > 0 { format!(", {kept} answer{} kept", if kept == 1 { "" } else { "s" }) } else { String::new() })
        } else { title };
        self.toast = Some(Toast { id, text: "Sending".into(), detail, good: true, until: f64::MAX, undo: !tight });
        tx.motion(crate::look::FLIGHT);
    }

    /// Sends the call waiting out its grace period, if any.
    pub fn commit_pending(&mut self) {
        let Some(Pending { mut ui, back, .. }) = self.pending.take() else { return };
        ui.call.tick();
        let ok = if back { ui.call.send_back() } else { ui.call.submit() };
        let u = &ui;
        let summary = if !ok {
            "Not delivered: the agent stopped waiting".into()
        } else if back {
            let n = u.call.q.iter().filter(|q| q.flagged && !q.reason.trim().is_empty()).count();
            format!("Sent back {n} question{}", if n == 1 { "" } else { "s" })
        } else {
            let parts: Vec<String> = (0..u.n()).filter(|&i| u.call.answered(i)).map(|i| crate::look::bare(&u.call.answer_text(i))).collect();
            if parts.is_empty() { "All questions skipped".into() } else { parts.join(" · ") }
        };
        let title = u.call.session_name();
        let lines = (0..u.n()).map(|i| {
            let a = if back && u.call.q[i].flagged { format!("Sent back: {}", u.call.q[i].reason.trim()) }
                    else { let t = crate::look::bare(&u.call.answer_text(i)); if t.is_empty() { "Skipped".into() } else { t } };
            (u.call.header(i), a, u.call.q[i].note.trim().to_string())
        }).collect();
        self.sent.insert(0, Sent { id: u.id, title: title.clone(), repo: u.call.repo(), summary, lines,
                                   outcome: if !ok { Outcome::Cancelled } else if back { Outcome::SentBack } else { Outcome::Answered }, at: SystemTime::now() });
        self.save_history();
        let text = if !ok { "Not delivered" } else if back { "Sent back" } else { "Sent" };
        self.toast = Some(Toast { id: u.id, text: text.into(), detail: title, good: ok, until: self.clock + 2.2, undo: false });
        self.signal_dock();
    }

    /// Puts the call waiting out its grace period back where it was; the pill flies back into a sheet.
    pub fn undo(&mut self, tx: &mut Tx) {
        let Some(p) = self.pending.take() else { return };
        let id = p.ui.id;
        let i = p.index.min(self.calls.len());
        self.calls.insert(i, p.ui);
        self.sel = Some(id);
        self.toast = Some(Toast { id: 0, text: "Restored".into(), detail: "Nothing was sent".into(), good: true, until: self.clock + 1.8, undo: false });
        tx.motion(crate::look::FLIGHT);
    }

    fn calls_or_pending(&self, id: u64) -> Option<&Ui> {
        self.pending.as_ref().map(|p| &p.ui).filter(|u| u.id == id).or(self.calls.iter().find(|u| u.id == id))
    }

    /// Drops a call from the inbox and selects the next waiting one.
    pub fn remove(&mut self, id: u64) {
        let i = self.calls.iter().position(|u| u.id == id);
        if let Some(i) = i {
            let u = self.calls.remove(i);
            if !matches!(u.call.state, CallState::Answered | CallState::SentBack) {
                self.sent.insert(0, Sent { id, title: u.call.session_name(), repo: u.call.repo(),
                    summary: if u.call.state == CallState::Expired { "Expired before an answer".into() } else { "The agent stopped waiting".into() },
                    outcome: if u.call.state == CallState::Expired { Outcome::Expired } else { Outcome::Cancelled }, at: SystemTime::now(), lines: Vec::new() });
                self.save_history();
            }
            if self.sel == Some(id) {
                self.sel = self.calls.get(i).or(self.calls.last()).map(|u| u.id);
                self.rest_fields();
            }
        }
        self.signal_dock();
    }

    /// The Dock: a badge with the waiting count, and its menu listing those calls (`huddle-call:ID`).
    pub fn signal_dock(&mut self) {
        crate::mac::badge(self.waiting());
        let items = self.calls.iter().filter(|u| u.call.live())
            .map(|u| rune::JumpItem::new(u.call.session_name(), format!("huddle-call:{}", u.id))).collect();
        rune::set_jump_list(rune::JumpList::new().category("Waiting", items));
        let live: Vec<(u64, String)> = self.calls.iter().filter(|u| u.call.live()).map(|u| (u.id, u.call.session_name())).collect();
        crate::mac::tray_update(live.len(), &live);
    }

    /// A pick from the Dock menu.
    pub fn open_url(&mut self, url: &str, tx: &mut Tx) {
        if let Some(id) = url.strip_prefix("huddle-call:").and_then(|n| n.parse().ok()).filter(|id| self.calls.iter().any(|u| u.id == *id)) {
            tx.animated();
            self.select_call(id);
        }
    }

    pub fn select_call(&mut self, id: u64) {
        self.sel = Some(id);
        self.picker_open = false;
        if let Some(u) = self.ui_mut(id) { u.seen = true; }
        self.rest_fields();
    }

    /// A call you arrive at listens for keys: no field of it starts out focused.
    fn rest_fields(&mut self) {
        self.filter.focused = false;
        self.back_open = false;
        if let Some(u) = self.cur_mut() {
            for e in u.note.iter_mut().chain(u.other.iter_mut()).chain(u.chat.iter_mut()).chain(u.reason.iter_mut()) { e.focused = false; }
        }
    }

    pub fn go_q(&mut self, d: isize) {
        self.nudge = None;
        if let Some(u) = self.cur_mut() {
            let n = u.n() as isize;
            // Multi-question calls end in a review page: … → last question → review → first.
            if n > 1 && u.review { u.review = false; u.qi = if d > 0 { 0 } else { (n - 1) as usize }; }
            else if n > 1 && d > 0 && u.qi as isize == n - 1 { u.review = true; }
            else { u.qi = ((u.qi as isize + d).rem_euclid(n)) as usize; }
            u.hover = None;
            let q = u.qi;
            u.unread[q] = false;
        }
    }

    /// Quit: a send in its grace period goes out; calls still waiting are dropped, which closes their hooks'
    /// connections so each agent falls back to Claude Code's own question dialog at once. The socket file goes too.
    pub fn shutdown(&mut self) {
        if self.persist { crate::mac::save_frame(); }
        self.commit_pending();
        self.calls.clear();
        if let Some(p) = self.socket_owned.take() { let _ = std::fs::remove_file(p); }
    }

    /// Whether a quit may go ahead now: with calls waiting it first asks (`quit_confirm` shows the sheet).
    pub fn quit_gate(&mut self) -> bool {
        if self.waiting() == 0 || self.quit_confirm { return true; }
        self.quit_confirm = true;
        false
    }

    /// Takes the live socket again after the Swift app let go of it.
    pub fn retry_listen(&mut self) {
        let Some(h) = self.handle.clone() else { return };
        let path = std::path::PathBuf::from(&self.socket);
        match crate::listen_on(&h, &path) {
            Ok(()) => {
                self.live_blocked = None;
                self.listen_err = None;
                self.socket_owned = Some(path);
                self.say("Listening", "Questions land here now", true);
            }
            Err(e) => self.live_blocked = Some(crate::blocked_message(&e, &self.socket)),
        }
    }

    pub fn matches_filter(&self, u: &Ui) -> bool {
        let f = self.filter.text.trim().to_lowercase();
        f.is_empty() || [u.call.session_name(), u.call.repo(), u.call.request.branch.clone()].iter().any(|t| t.to_lowercase().contains(&f))
    }

    fn history_path() -> std::path::PathBuf { huddle_core::wire::huddle_home().join("next-rune-history.json") }

    /// Answered calls from earlier runs, newest first.
    pub fn load_history(&mut self) {
        self.persist = true;
        if let Some(v) = std::fs::read(Self::history_path()).ok().and_then(|d| serde_json::from_slice::<Vec<Sent>>(&d).ok()) {
            let offset = self.next_id;
            self.sent = v.into_iter().enumerate().map(|(i, mut x)| { x.id = 1_000_000 + offset + i as u64; x }).collect();
        }
    }

    fn save_history(&mut self) {
        self.sent.truncate(20);
        if !self.persist { return; }
        if let Ok(d) = serde_json::to_vec_pretty(&self.sent) { let _ = std::fs::write(Self::history_path(), d); }
    }

    /// A text field has the keyboard: bare-key shortcuts stand down.
    pub fn typing(&self) -> bool {
        // Only a field on screen counts: a drawer or panel closed under a focused field must not leave the keys dead.
        let on = |v: &Vec<TextEdit>, shown: bool| shown && v.iter().any(|e| e.focused);
        self.filter.focused || self.calls.iter().filter(|u| Some(u.id) == self.sel).any(|u|
            on(&u.other, true) || on(&u.chat, true) || on(&u.note, u.drawer == Drawer::Note) || on(&u.reason, self.back_open))
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Field { Note, Other, Chat, Reason }

pub fn poll(s: &mut Huddle, t: f64, tx: &mut Tx) -> bool {
    s.clock = t;
    let mut changed = false;
    if t - s.last_tick >= 1.0 || s.last_tick == 0.0 {
        s.last_tick = t;
        let mut expired = false;
        for u in &mut s.calls { expired |= u.call.tick(); }
        if expired { s.signal_dock(); }
        // An expired sheet lingers long enough to be read, then files itself under Sent; dropping
        // the call also releases the hook's connection.
        let now = s.clock;
        for u in &mut s.calls { if !u.call.live() && u.closed_at.is_none() { u.closed_at = Some(now); } }
        let stale: Vec<u64> = s.calls.iter().filter(|u| u.call.state == CallState::Expired && u.closed_at.is_some_and(|c| now - c >= EXPIRED_LINGER)).map(|u| u.id).collect();
        if !stale.is_empty() { tx.animated(); }
        for id in stale { s.remove(id); }
        changed = true;
    }
    if s.toast.as_ref().is_some_and(|x| t >= x.until) { s.toast = None; changed = true; }
    for u in &mut s.calls {
        match u.hover_off {
            Some(at) if t >= at => { u.hover = None; u.hover_off = None; changed = true; }
            Some(_) => tx.wake_after(Duration::from_millis(30)),
            None => {}
        }
    }
    if let Some((id, qi, at)) = s.advance_at.filter(|a| t >= a.2) {
        s.advance_at = None;
        let _ = at;
        if s.sel == Some(id) && s.cur().is_some_and(|u| u.qi == qi && !u.review) && !s.typing() { tx.animated(); s.go_q(1); changed = true; }
    } else if s.advance_at.is_some() { tx.wake_after(Duration::from_millis(60)); }
    if s.inject_at.is_some_and(|at| t >= at) {
        s.inject_at = None;
        s.arrive(huddle_core::fixtures::demo_requests().remove(0), None);
        tx.animated();
        changed = true;
    }
    if let Some(p) = &s.pending {
        if t >= p.at { tx.animated(); s.commit_pending(); } else { tx.wake_after(Duration::from_secs_f64((p.at - t).min(0.05))); }
        return true;
    }
    tx.wake_after(Duration::from_millis(1000));
    changed
}


impl Huddle {
    /// The side chat is always open: this just puts the caret in its box.
    pub fn focus_chat(&mut self) {
        if let Some(u) = self.cur_mut() { let q = u.qi; u.unread[q] = false; u.chat[q].focused = true; }
    }

    pub fn step_call(&mut self, d: isize) {
        if self.calls.is_empty() { return; }
        let i = self.calls.iter().position(|u| Some(u.id) == self.sel).unwrap_or(0) as isize;
        let id = self.calls[(i + d).rem_euclid(self.calls.len() as isize) as usize].id;
        self.select_call(id);
    }
}

pub fn on_key(s: &mut Huddle, e: &KeyEvent, tx: &mut Tx) -> bool {
    let m = e.mods;
    // The send-back form owns the keyboard: ⌘↵ sends, Esc closes, everything else is for its fields.
    if s.back_open {
        return match &e.key {
            Key::Enter if m.cmd => { s.finish(true, tx); true }
            Key::Escape => { s.back_open = false; tx.blur(); true }
            Key::Command('z') if s.pending.is_some() => { s.undo(tx); true }
            _ => false,
        };
    }
    match &e.key {
        Key::Enter if m.cmd => { s.finish(m.shift, tx); return true; }
        Key::Command(c) if c.is_ascii_digit() => {
            let n = c.to_digit(10).unwrap_or(0) as usize;
            // The number counts the rows you can see, so it follows the filter.
            if let Some(id) = s.calls.iter().filter(|u| s.matches_filter(u)).nth(n.wrapping_sub(1)).map(|u| u.id) { s.select_call(id); }
            return true;
        }
        Key::Command('/') | Key::Command('j') => { s.focus_chat(); return true; }
        Key::Command('f') if s.calls.len() >= FILTER_FROM => { s.filter.focused = true; return true; }
        Key::Command(c @ ('[' | ']')) if !s.calls.is_empty() => { s.step_call(if *c == ']' { 1 } else { -1 }); return true; }
        Key::Command('z') if s.pending.is_some() => { s.undo(tx); return true; }
        Key::Escape => {
            if s.typing() { tx.blur(); return true; }
            if s.quit_confirm { s.quit_confirm = false; return true; }
            if s.picker_open { s.picker_open = false; return true; }
            if s.theme_open { s.theme_open = false; return true; }
            if s.help_open { s.help_open = false; return true; }
            if let Some(u) = s.cur_mut() { if u.drawer != Drawer::None { u.drawer = Drawer::None; return true; } }
            return false;
        }
        _ => {}
    }
    if s.typing() || m.cmd || m.ctrl { return false; }
    if e.key == Key::Text("?".into()) { s.help_open = !s.help_open; return true; }
    let Some(u) = s.cur() else { return false };
    if u.review {
        // On the review page a number opens that question to change it.
        if let Key::Text(t) = &e.key && let Some(d) = t.parse::<usize>().ok().filter(|d| (1..=u.n()).contains(d)) {
            if let Some(u) = s.cur_mut() { u.qi = d - 1; u.review = false; u.hover = None; }
            return true;
        }
        // Return on the page that says "Before you send" sends.
        if e.key == Key::Enter { s.finish(false, tx); return true; }
        if !matches!(e.key, Key::Left | Key::Right | Key::Tab) { return false; }
    }
    let (id, qi, n_opts) = (u.id, u.qi, u.opts(u.qi));
    match &e.key {
        Key::Text(t) => match t.as_str() {
            d if d.len() == 1 && d.chars().all(|c| c.is_ascii_digit()) => {
                let k = d.parse::<usize>().unwrap_or(0);
                if (1..=n_opts + 1).contains(&k) { s.pick_with(id, qi, k - 1, true, tx); }
            }
            // As in the Swift app, Space on the picked single choice lets it go.
            " " => {
                let f = u.focus[qi];
                if !u.call.multi(qi) && u.call.q[qi].picked.contains(&f) { s.clear_answer(id, qi); } else { s.pick_with(id, qi, f, true, tx); }
            }
            "o" => s.pick(id, qi, n_opts, tx),
            "n" => {
                if let Some(u) = s.cur_mut() { u.drawer = Drawer::Note; u.note[qi].focused = true; }
                tx.scroll_into_view("drawer-note");
            }
            "/" => s.focus_chat(),
            _ => return false,
        },
        // Down past Something else drops into the note, as in the Swift app.
        Key::Down if u.focus[qi] >= n_opts && u.call.live() => {
            if let Some(u) = s.cur_mut() { u.drawer = Drawer::Note; u.note[qi].focused = true; }
            tx.scroll_into_view("drawer-note");
        }
        Key::Up | Key::Down => {
            if let Some(u) = s.cur_mut() {
                let f = u.focus[qi] as isize + if e.key == Key::Up { -1 } else { 1 };
                u.focus[qi] = f.clamp(0, n_opts as isize) as usize;
                    }
        }
        Key::Backspace | Key::Delete => s.clear_answer(id, qi),
        Key::Left => s.go_q(-1),
        Key::Right => s.go_q(1),
        Key::Tab => s.go_q(if m.shift { -1 } else { 1 }),
        Key::Enter => { let f = u.focus[qi]; if !u.call.q[qi].picked.contains(&f) { s.pick_with(id, qi, f, true, tx); } else { s.go_q(1); } }
        _ => return false,
    }
    true
}

pub fn model_label(m: &str) -> String {
    MODELS.iter().find(|x| x.0 == m).map_or(m.to_string(), |x| x.1.split(' ').next().unwrap_or(m).to_string())
}
pub fn efforts() -> &'static [&'static str] { EFFORTS }

fn msg(mine: bool, text: &str, live: bool) -> ChatMsg {
    ChatMsg { mine, text: text.into(), time: SystemTime::now(), live, failed: false, tool: None, pick: None }
}

/// Named states for `--snap --scene <name>`.
pub static SCENES: &[(&str, fn(&mut Huddle))] = &[
    ("idle", |s| {
        s.calls.clear();
        s.sel = None;
        for (i, (t, r, sum, o)) in [("Add SSO login to the admin console", "atlas-api", "OIDC with PKCE · Redis", Outcome::Answered),
                                  ("ledger-core", "ledger-core", "Sent back 1 question", Outcome::SentBack),
                                  ("Redesign the onboarding flow", "pebble-web", "The agent stopped waiting", Outcome::Cancelled)].into_iter().enumerate() {
            let lines: Vec<(String, String, String)> = if i == 0 { vec![("Auth method".into(), "OIDC with PKCE".into(), "Reuse the Okta tenant from the support tools.".into()),
                                         ("Session store".into(), "Redis".into(), String::new())] } else { Vec::new() };
            s.sent.push(Sent { id: 100 + i as u64, title: t.into(), repo: r.into(), summary: sum.into(), outcome: o,
                               at: SystemTime::now() - Duration::from_secs(60 * (3 + 17 * i as u64)), lines });
        }
        s.open_sent = Some(100);
    }),
    ("icon", |s| s.icon = true),
    ("blocked", |s| { s.calls.clear(); s.sel = None; s.live_blocked = Some(crate::blocked_message(&std::io::Error::from(std::io::ErrorKind::AddrInUse), "~/.huddle/gui.sock")); }),
    ("quit", |s| { s.quit_confirm = true; }),
    ("crowd", |s| {
        for r in huddle_core::fixtures::demo_requests().into_iter().chain(huddle_core::fixtures::demo_requests()) { s.arrive(r, None); }
        s.filter.replace_text("onboard");
    }),
    ("arrive", |s| { s.calls.clear(); s.sel = None; s.inject_at = Some(0.8); }),
    ("ledger", |s| { let u = s.calls.remove(2); s.calls.truncate(0); s.sel = Some(u.id); s.calls.push(u); }),
    ("one", |s| { s.calls.truncate(1); }),
    ("picked", |s| {
        s.calls.truncate(1);
        let u = &mut s.calls[0];
        u.call.select(0, 0);
        u.focus[0] = 0;
    }),
    ("multi", |s| {
        s.sel = Some(s.calls[1].id);
        let u = &mut s.calls[1];
        u.qi = 1;
        u.call.select(0, 1);
        u.call.select(1, 0);
        u.call.select(1, 2);
        u.focus[1] = 2;
    }),
    ("chat", |s| {
        s.calls.truncate(1);
        let u = &mut s.calls[0];
        u.call.select(0, 1);
        u.focus[0] = 1;
        u.call.threads[0].push(msg(true, "Which one is less work if we later need SCIM provisioning too?", false));
        let mut r = msg(false, "OIDC. Every IdP that offers SCIM also offers OIDC, and the provisioning endpoint is separate from sign-in, so nothing you build now is thrown away.\n\n- **OIDC + PKCE**: two days, no client secret in the browser\n- **SAML**: four days, and XML signature handling is where most SSO bugs live", false);
        r.pick = Some(Pick { q: 0, options: vec![0] });
        u.call.threads[0].push(r);
        u.call.threads[0].push(msg(true, "And magic links?", false));
        let mut live = msg(false, "Magic links skip the IdP entirely, so admins at larger customers would lose", true);
        live.tool = None;
        u.call.threads[0].push(live);
    }),
    ("tool", |s| {
        s.calls.truncate(1);
        let u = &mut s.calls[0];
        u.call.threads[0].push(msg(true, "What did the agent already try?", false));
        let mut live = msg(false, "", true);
        live.tool = Some("Reading the main conversation".into());
        u.call.threads[0].push(live);
    }),
    ("note", |s| {
        s.calls.truncate(1);
        let u = &mut s.calls[0];
        u.call.select(0, 0);
        u.drawer = Drawer::Note;
        u.note[0].replace_text("We already run Okta for the support tools, so reuse that tenant.");
        u.call.q[0].note = u.note[0].text.clone();
    }),
    ("other", |s| {
        s.calls.truncate(1);
        let u = &mut s.calls[0];
        u.call.select(0, 3);
        u.focus[0] = 3;
        u.other[0].replace_text("Passkeys first, OIDC as the fallback");
        u.call.q[0].other = u.other[0].text.clone();
    }),
    ("review", |s| {
        s.calls.truncate(1);
        let u = &mut s.calls[0];
        u.call.select(0, 0);
        u.call.select(1, 1);
        u.qi = 1;
        u.focus[1] = 1;
        u.review = true;
        u.note[0].replace_text("Reuse the Okta tenant from the support tools.");
        u.call.q[0].note = u.note[0].text.clone();
    }),
    ("back", |s| {
        s.calls.truncate(1);
        let u = &mut s.calls[0];
        u.call.select(1, 1);
        u.reason[0].replace_text("SSO is out of scope for this sprint; we only need the invite flow fixed.");
        u.call.q[0].reason = u.reason[0].text.clone();
        u.call.q[0].flagged = true;
        s.back_open = true;
    }),
    ("help", |s| { s.calls.truncate(1); s.help_open = true; }),
    ("undo", |s| {
        let ui = s.calls.remove(0);
        s.sel = s.calls.first().map(|u| u.id);
        s.toast = Some(Toast { id: ui.id, text: "Sending".into(), detail: ui.call.session_name(), good: true, until: f64::MAX, undo: true });
        s.pending = Some(Pending { ui, back: false, at: 1e9, index: 0 });
    }),
    ("cancelled", |s| { s.calls.truncate(1); s.calls[0].call.cancel(); }),
    ("toast", |s| {
        s.calls.remove(0);
        s.sel = s.calls.first().map(|u| u.id);
        s.sent.push(Sent { id: 99, title: "Add SSO login to the admin console".into(), repo: "atlas-api".into(), summary: "OIDC with PKCE · Redis".into(), outcome: Outcome::Answered, at: SystemTime::now(), lines: Vec::new() });
        s.toast = Some(Toast { id: 99, text: "Sent".into(), detail: "Add SSO login to the admin console".into(), good: true, until: 1e9, undo: false });
    }),
];
