use crate::palette::{score, Act, Cmd};
use crate::theme;
use futures::channel::mpsc::{UnboundedReceiver, UnboundedSender};
use futures::StreamExt;
use gpui::*;
use gpui_component::input::{InputEvent, InputState, TextareaState};
use gpui_component::{ActiveTheme, IconName, ThemeMode};
use huddle_core::{AgentEvent, Call, CallState, Notice, Prefs, Request, ServerEvent, EFFORTS, MODELS};
use std::sync::Arc;
use std::time::{Duration, Instant};

pub enum Msg {
    Server(ServerEvent),
    Agent(u64, u64, AgentEvent),
}

pub struct QUi {
    pub other: Entity<InputState>,
    pub note: Entity<TextareaState>,
    pub reason: Entity<TextareaState>,
    pub chat: Entity<InputState>,
    pub note_open: bool,
}

pub struct Slot {
    pub call: Call,
    /// Not looked at yet: the rail shows a dot until the call is selected.
    pub seen: bool,
    /// Stable ⌘n number: kept while the call lives, the smallest free one goes to a new call.
    pub num: usize,
    pub qi: usize,
    pub cursor: Vec<usize>,
    pub ui: Vec<QUi>,
    pub unread: Vec<bool>,
    pub chat_scroll: ScrollHandle,
    pub born: Instant,
    _subs: Vec<Subscription>,
}

/// Window state this app remembers between launches (core's Prefs keeps model/effort).
#[derive(Default, serde::Serialize, serde::Deserialize)]
pub struct UiState { pub chat_open: bool, pub chat_width: Option<f32>, pub theme: Option<String> }

impl UiState {
    fn path() -> std::path::PathBuf { huddle_core::wire::huddle_home().join("next-gpui-ui.json") }
    pub fn load() -> Self { std::fs::read(Self::path()).ok().and_then(|d| serde_json::from_slice(&d).ok()).unwrap_or_default() }
    pub fn save(&self) { let _ = std::fs::write(Self::path(), serde_json::to_vec_pretty(self).unwrap_or_default()); }
}

pub const GRACE: Duration = Duration::from_millis(5000);

pub struct Pending { pub slot: Slot, pub idx: usize, pub send_back: bool, pub at: Instant, pub gen: u64 }

pub struct Past { pub title: String, pub repo: String, pub outcome: &'static str, pub at: Instant }

pub struct PaletteState {
    pub input: Entity<InputState>,
    pub sel: usize,
    pub born: Instant,
    pub scroll: ScrollHandle,
    _sub: Subscription,
}

pub struct Huddle {
    pub calls: Vec<Slot>,
    pub sel: usize,
    pub history: Vec<Past>,
    pub palette: Option<PaletteState>,
    pub chat_open: bool,
    pub send_back: bool,
    pub toast: Option<(String, Instant, bool)>,
    pub prefs: Prefs,
    pub focus: FocusHandle,
    pub tx: UnboundedSender<Msg>,
    pub socket: String,
    pub socket_file: std::path::PathBuf,
    pub pending: Option<Pending>,
    pub apply_hover: Option<(usize, Vec<usize>)>,
    pub help: bool,
    repaint_pending: bool,
    pub kb_active: bool,
    pub left_w: f32,
    pub right_w: f32,
    pub cmd_held: bool,
    pub answered_total: usize,
    pub hover_opt: Option<usize>,
    pub chat_width: Option<f32>,
    pub drag_chat: bool,
    calls_sel_id: Option<u64>,
    pub key_pick: bool,
    pub nudge: Option<(u64, usize, Instant)>,
    gen: u64,
    pub live: bool,
    pub demo: bool,
}

impl Huddle {
    pub fn new(rx: UnboundedReceiver<Msg>, tx: UnboundedSender<Msg>, socket_file: std::path::PathBuf, socket: String, live: bool, demo: bool,
               window: &mut Window, cx: &mut Context<Self>) -> Self {
        let mut rx = rx;
        cx.spawn_in(window, async move |this, cx| {
            while let Some(m) = rx.next().await {
                if this.update_in(cx, |this, window, cx| this.on_msg(m, window, cx)).is_err() { break; }
            }
        }).detach();
        cx.spawn_in(window, async move |this, cx| loop {
            cx.background_executor().timer(Duration::from_millis(1000)).await;
            if this.update_in(cx, |this, window, cx| this.tick(window, cx)).is_err() { break; }
        }).detach();
        cx.on_release(|this, _| { this.flush(None); this.calls.clear(); }).detach();
        cx.on_app_quit(|this, _| { this.flush(None); this.calls.clear(); let _ = std::fs::remove_file(&this.socket_file); async {} }).detach();
        let focus = cx.focus_handle();
        window.focus(&focus, cx);
        let ui = UiState::load();
        Huddle { calls: vec![], sel: 0, history: vec![], palette: None, chat_open: ui.chat_open, send_back: false, toast: None,
                 prefs: Prefs::load(), focus, tx, socket, socket_file, pending: None, apply_hover: None, help: false, repaint_pending: false, kb_active: false, left_w: 0., right_w: 0., cmd_held: false, answered_total: 0, hover_opt: None, chat_width: ui.chat_width, drag_chat: false, calls_sel_id: None, key_pick: false, nudge: None, gen: 0, live, demo }
    }

    pub fn cur(&self) -> Option<&Slot> { self.calls.get(self.sel) }
    pub fn cur_mut(&mut self) -> Option<&mut Slot> { self.calls.get_mut(self.sel) }

    fn on_msg(&mut self, m: Msg, window: &mut Window, cx: &mut Context<Self>) {
        match m {
            Msg::Server(ServerEvent::Arrived { id, request, reply }) => {
                if request.questions.is_empty() { drop(reply); return; } // nothing to answer: the hook falls back to Claude Code's dialog
                self.add_call(id, request, Some(reply), window, cx);
                crate::dock::attention(self.calls.iter().filter(|s| s.call.live()).count());
            }
            Msg::Server(ServerEvent::Dropped { id }) => {
                if let Some(p) = self.pending.as_mut().filter(|p| p.slot.call.id == id) { p.slot.call.cancel(); }
                if let Some(s) = self.calls.iter_mut().find(|s| s.call.id == id) {
                    if s.call.live() {
                        s.call.cancel();
                        let n = title(&s.call);
                        self.toast(format!("{n}: the agent stopped waiting"), false);
                    }
                }
            }
            Msg::Agent(cid, req, ev) => {
                let streaming = matches!(ev, AgentEvent::Delta(_) | AgentEvent::Tool(_));
                let chat_open = self.chat_open;
                let sel_id = self.cur().map(|s| s.call.id);
                if let Some(p) = self.pending.as_mut().filter(|p| p.slot.call.id == cid) { p.slot.call.handle(req, ev); return; }
                let Some(s) = self.calls.iter_mut().find(|s| s.call.id == cid) else { return };
                let notice = s.call.handle(req, ev);
                for (qi, u) in s.ui.iter().enumerate().filter(|_| !streaming) {
                    let (note, reason) = (s.call.q[qi].note.clone(), s.call.q[qi].reason.clone());
                    if u.note.read(cx).value().as_ref() != note {
                        u.note.update(cx, |st, cx| st.set_value(note, window, cx));
                    }
                    if u.reason.read(cx).value().as_ref() != reason {
                        u.reason.update(cx, |st, cx| st.set_value(reason, window, cx));
                    }
                }
                let thread_q = s.qi;
                if s.call.q.iter().any(|q| q.drafted && !q.note.is_empty()) {
                    for (qi, u) in s.ui.iter_mut().enumerate() { if s.call.q[qi].drafted { u.note_open = true; } }
                }
                s.chat_scroll.scroll_to_bottom();
                match notice {
                    Some(Notice::Unread { q }) if !(chat_open && sel_id == Some(cid) && q == thread_q) => s.unread[q] = true,
                    Some(Notice::Unread { .. }) => {
                        let chat = s.ui[thread_q].chat.clone();
                        if chat.read(cx).value().is_empty() && chat.focus_handle(cx).is_focused(window) { window.focus(&self.focus, cx); }
                    }
                    Some(Notice::Info(t)) => self.toast(t, false),
                    _ => {}
                }
                if streaming { self.repaint_soon(cx); return; }
            }
        }
        cx.notify();
    }

    /// Streaming deltas arrive far faster than the eye reads; repaint at most every 50 ms.
    fn repaint_soon(&mut self, cx: &mut Context<Self>) {
        if self.repaint_pending { return; }
        self.repaint_pending = true;
        cx.spawn(async move |this, cx| {
            cx.background_executor().timer(Duration::from_millis(50)).await;
            let _ = this.update(cx, |this, cx| { this.repaint_pending = false; cx.notify(); });
        }).detach();
    }

    pub fn add_call(&mut self, id: u64, request: Request, reply: Option<huddle_core::Replier>, window: &mut Window, cx: &mut Context<Self>) {
        let announce = reply.is_some(); // preloaded demo calls arrive silently
        let mut call = Call::new(id, request, reply);
        let tx = self.tx.clone();
        call.set_agent_sink(Arc::new(move |req, ev| { let _ = tx.unbounded_send(Msg::Agent(id, req, ev)); }));
        let n = call.q.len();
        let mut subs = vec![];
        let mut ui = vec![];
        for qi in 0..n {
            let other = cx.new(|cx| InputState::new(window, cx).placeholder("Type your own answer"));
            let note = cx.new(|cx| TextareaState::new(window, cx).auto_grow(2, 8).placeholder("Context for the agent: constraints, reasons, what to avoid"));
            let reason = cx.new(|cx| TextareaState::new(window, cx).auto_grow(2, 6).placeholder("What should the agent ask instead?"));
            let chat = cx.new(|cx| InputState::new(window, cx).placeholder("Ask about this question · /note drafts a note"));
            subs.push(cx.subscribe_in(&other, window, move |this, st, ev: &InputEvent, window, cx| {
                let v = st.read(cx).value().to_string();
                let Some(s) = this.calls.iter_mut().find(|s| s.call.id == id) else { return };
                match ev {
                    InputEvent::Change => {
                        s.call.q[qi].other = v;
                        let oi = s.call.other_index(qi);
                        if !s.call.q[qi].other.is_empty() && !s.call.q[qi].picked.contains(&oi) { s.call.select(qi, oi); }
                    }
                    InputEvent::PressEnter { .. } => this.focus_root(window, cx),
                    _ => {}
                }
                cx.notify();
            }));
            subs.push(cx.subscribe_in(&note, window, move |this, st, ev: &InputEvent, _, cx| {
                if !matches!(ev, InputEvent::Change) { return; }
                let v = st.read(cx).value().to_string();
                let Some(s) = this.calls.iter_mut().find(|s| s.call.id == id) else { return };
                if s.call.q[qi].note != v { s.call.q[qi].note = v; s.call.note_typed(qi); }
                cx.notify();
            }));
            subs.push(cx.subscribe_in(&reason, window, move |this, st, ev: &InputEvent, _, cx| {
                if !matches!(ev, InputEvent::Change) { return; }
                let v = st.read(cx).value().to_string();
                let Some(s) = this.calls.iter_mut().find(|s| s.call.id == id) else { return };
                s.call.q[qi].reason = v;
                if !s.call.q[qi].reason.trim().is_empty() { s.call.q[qi].flagged = true; }
                cx.notify();
            }));
            subs.push(cx.subscribe_in(&chat, window, move |this, st, ev: &InputEvent, window, cx| {
                if matches!(ev, InputEvent::Focus | InputEvent::Blur) { cx.notify(); return; }
                if !matches!(ev, InputEvent::PressEnter { .. }) { return; }
                let v = st.read(cx).value().to_string();
                if v.trim().is_empty() { return; }
                st.update(cx, |st, cx| st.set_value("", window, cx));
                this.run(Act::Ask(v), window, cx);
            }));
            ui.push(QUi { other, note, reason, chat, note_open: false });
        }
        let num = (1..).find(|n| !self.calls.iter().chain(self.pending.as_ref().map(|p| &p.slot)).any(|s| s.num == *n)).unwrap_or(1);
        let first = self.calls.is_empty();
        let name = title(&call);
        self.calls.push(Slot { call, num, seen: first, qi: 0, cursor: vec![0; n], ui, unread: vec![false; n], chat_scroll: ScrollHandle::new(),
                               born: Instant::now(), _subs: subs });
        if self.calls.len() == 1 { self.sel = 0; }
        else if announce { self.toast(format!("New question · {name}  ⌘{num}"), false); }
        cx.notify();
    }

    fn tick(&mut self, _w: &mut Window, cx: &mut Context<Self>) {
        let mut expired = vec![];
        for s in &mut self.calls { if s.call.tick() { expired.push(title(&s.call)); } }
        for n in expired { self.toast(format!("{n}: timed out"), false); }
        if self.toast.as_ref().is_some_and(|t| t.1.elapsed() > Duration::from_millis(2600)) { self.toast = None; }
        crate::dock::badge(self.calls.iter().filter(|s| s.call.live()).count());
        if !self.calls.is_empty() || self.toast.is_some() || huddle_core::call::now_secs() % 10 == 0 { cx.notify(); }
    }

    pub fn toast(&mut self, t: impl Into<String>, ok: bool) { self.toast = Some((t.into(), Instant::now(), ok)); }

    pub fn focus_root(&mut self, window: &mut Window, cx: &mut Context<Self>) { window.focus(&self.focus, cx); }

    pub fn text_focused(&self, window: &Window, cx: &App) -> bool {
        window.focused(cx).is_some_and(|f| f != self.focus)
    }

    fn finish_slot(&mut self, s: Slot, outcome: &'static str, ok: bool) {
        let outcome = if ok { outcome } else { "Cancelled" };
        let name = title(&s.call);
        self.history.insert(0, Past { title: name.clone(), repo: s.call.repo(), outcome, at: Instant::now() });
        self.history.truncate(5);
        if ok && (outcome == "Answered" || outcome == "Sent back") { self.answered_total += 1; }
        self.toast(if ok { match outcome { "Answered" => format!("Sent to {name}"), "Sent back" => format!("Sent back to {name}"), o => format!("{o} · {name}") } } else { format!("{name}: the agent had already stopped waiting") }, ok);
        self.sel = self.sel.min(self.calls.len().saturating_sub(1));
        self.send_back = false;
        crate::dock::badge(self.calls.iter().filter(|s| s.call.live()).count());
    }

    pub fn save_ui(&self, cx: &App) {
        UiState { chat_open: self.chat_open, chat_width: self.chat_width, theme: Some(if cx.theme().is_dark() { "dark" } else { "light" }.into()) }.save();
    }

    /// Submit and send back wait a short grace period so they can be undone before the hook hears.
    fn hold(&mut self, send_back: bool, cx: &mut Context<Self>) {
        self.flush(None);
        if self.cur().is_some_and(|s| s.call.remaining_secs() <= GRACE.as_secs() as i64 + 2) {
            let slot = self.calls.remove(self.sel);
            self.sel = self.sel.min(self.calls.len().saturating_sub(1));
            self.send_back = false;
            self.gen += 1;
            self.pending = Some(Pending { slot, idx: self.sel, send_back, at: Instant::now(), gen: self.gen });
            self.flush(None);
            return;
        }
        let slot = self.calls.remove(self.sel);
        self.sel = self.sel.min(self.calls.len().saturating_sub(1));
        self.send_back = false;
        self.gen += 1;
        let gen = self.gen;
        self.pending = Some(Pending { slot, idx: self.sel, send_back, at: Instant::now(), gen });
        cx.spawn(async move |this, cx| {
            cx.background_executor().timer(GRACE).await;
            let _ = this.update(cx, |this, cx| { this.flush(Some(gen)); cx.notify(); });
        }).detach();
    }

    /// Sends the held answer now (all of them when `gen` is None).
    pub fn flush(&mut self, gen: Option<u64>) {
        if gen.is_some() && self.pending.as_ref().map(|p| p.gen) != gen { return; }
        let Some(mut p) = self.pending.take() else { return };
        let resp = if p.send_back { p.slot.call.send_back_response() } else { Some(p.slot.call.answer_response()) };
        let ok = if p.send_back { p.slot.call.send_back() } else { p.slot.call.submit() };
        if self.demo { println!("{}", serde_json::to_string(&resp).unwrap_or_default()); }
        self.finish_slot(p.slot, if p.send_back { "Sent back" } else { "Answered" }, ok);
    }

    fn undo(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let Some(p) = self.pending.take() else { return };
        let i = p.idx.min(self.calls.len());
        self.calls.insert(i, p.slot);
        self.sel = i;
        self.send_back = p.send_back;
        self.toast("Not sent. Carry on.", true);
        self.focus_root(window, cx);
    }

    /// The one entry point for every action: keys, clicks and the palette.
    pub fn run(&mut self, act: Act, window: &mut Window, cx: &mut Context<Self>) {
        self.calls_sel_id = self.cur().map(|s| s.call.id);
        if matches!(act, Act::Question(_) | Act::NextQuestion(_) | Act::Call(_)) { self.hover_opt = None; self.nudge = None; }
        let (model, effort) = (self.prefs.model.clone(), self.prefs.effort.clone());
        match act {
            Act::Palette => { self.open_palette("", window, cx); return; }
            Act::Undo => { self.undo(window, cx); cx.notify(); return; }
            Act::ClearEnded => {
                let (ended, live): (Vec<Slot>, Vec<Slot>) = std::mem::take(&mut self.calls).into_iter().partition(|s| !s.call.live());
                let sel_id = self.calls_sel_id.take();
                self.calls = live;
                for s in ended { let o = if s.call.state == CallState::Expired { "Timed out" } else { "Cancelled" }; self.finish_slot(s, o, true); }
                self.sel = sel_id.and_then(|id| self.calls.iter().position(|s| s.call.id == id)).unwrap_or(0);
                self.toast = None;
                cx.notify();
                return;
            }
            Act::Theme => {
                let mode = if cx.theme().is_dark() { ThemeMode::Light } else { ThemeMode::Dark };
                theme::apply(mode, Some(window), cx);
                self.save_ui(cx);
            }
            Act::ToggleChat => {
                self.chat_open = !self.chat_open;
                if let Some(s) = self.cur_mut() { let q = s.qi; s.unread[q] = false; }
                if !self.chat_open { self.focus_root(window, cx); }
                self.save_ui(cx);
            }
            Act::Help => { self.help = !self.help; self.palette = None; cx.notify(); return; }
            Act::Escape => {
                if self.help { self.help = false; }
                else if self.palette.is_some() { self.palette = None; }
                else if self.text_focused(window, cx) { }
                else if self.send_back { self.send_back = false; }
                else if let Some(s) = self.cur_mut() { let q = s.qi; s.ui[q].note_open = !s.call.q[q].note.is_empty(); }
                self.focus_root(window, cx);
            }
            Act::Model(m) => { self.prefs.model = m.into(); self.prefs.save(); self.toast(format!("Assistant model: {}", label_of(m)), true); }
            Act::Effort(e) => { self.prefs.effort = e.into(); self.prefs.save(); self.toast(format!("Assistant effort: {e}"), true); }
            Act::Call(i) => if i < self.calls.len() { self.sel = i; self.send_back = false; self.calls[i].seen = true; }
            _ => {}
        }
        let chat_open = self.chat_open;
        let Some(s) = self.calls.get_mut(self.sel) else { self.key_pick = false; cx.notify(); return };
        let qi = s.qi;
        let live = s.call.live();
        match act {
            Act::Pick(oi) if live && !self.send_back && oi <= s.call.other_index(qi) => {
                if oi == s.call.other_index(qi) { return self.run(Act::Other, window, cx); }
                s.call.select(qi, oi);
                s.cursor[qi] = oi;
                let key_pick = std::mem::take(&mut self.key_pick);
                let quiet = s.call.request.questions[qi].options[oi].preview.as_deref().is_none_or(|p| p.trim().is_empty());
                let next = (1..s.call.q.len()).map(|d| (qi + d) % s.call.q.len()).find(|&i| !s.call.answered(i));
                if let (false, Some(next)) = (s.call.multi(qi), next) {
                    if !(key_pick && quiet && !chat_open) {
                        self.nudge = Some((s.call.id, next, Instant::now()));
                    } else {
                        self.gen += 1;
                        let (gen, id) = (self.gen, s.call.id);
                        cx.spawn(async move |this, cx| {
                            cx.background_executor().timer(Duration::from_millis(380)).await;
                            let _ = this.update(cx, |this, cx| {
                                if this.gen != gen { return; }
                                if let Some(s) = this.calls.iter_mut().find(|s| s.call.id == id).filter(|s| s.qi == qi) { s.qi = next; cx.notify(); }
                            });
                        }).detach();
                    }
                }
            }
            Act::Other if live => {
                let oi = s.call.other_index(qi);
                s.cursor[qi] = oi;
                if !s.call.q[qi].picked.contains(&oi) { s.call.select(qi, oi); }
                let h = s.ui[qi].other.clone();
                h.update(cx, |st, cx| st.focus(window, cx));
            }
            Act::Clear if live => { s.call.clear(qi); let o = s.ui[qi].other.clone(); o.update(cx, |st, cx| st.set_value("", window, cx)); }
            Act::Cursor(d) => {
                let n = s.call.other_index(qi) as isize + 1;
                s.cursor[qi] = (s.cursor[qi] as isize + d).rem_euclid(n) as usize;
            }
            Act::ToggleCursor => { let c = s.cursor[qi]; return self.run(Act::Pick(c), window, cx); }
            Act::Question(i) => if i < s.call.q.len() { s.qi = i; if chat_open { s.unread[i] = false; } }
            Act::NextQuestion(d) => {
                let n = s.call.q.len() as isize;
                s.qi = (s.qi as isize + d).clamp(0, n - 1) as usize;
                if chat_open { let q = s.qi; s.unread[q] = false; }
            }
            Act::Note => {
                s.ui[qi].note_open = true;
                let h = s.ui[qi].note.clone();
                h.update(cx, |st, cx| st.focus(window, cx));
            }
            Act::DraftNote => { s.ui[qi].note_open = true; s.call.draft_note(qi, &model, &effort); }
            Act::UndoDraft => {
                s.call.undo_draft(qi);
                let v = s.call.q[qi].note.clone();
                let h = s.ui[qi].note.clone();
                h.update(cx, |st, cx| st.set_value(v, window, cx));
            }
            Act::Chat => {
                self.chat_open = true;
                s.unread[qi] = false;
                let h = s.ui[qi].chat.clone();
                h.update(cx, |st, cx| st.focus(window, cx));
            }
            Act::Ask(text) if live => {
                self.chat_open = true;
                s.call.send_chat(qi, &text, &model, &effort);
                s.chat_scroll.scroll_to_bottom();
            }
            Act::AgentPicks if live => {
                let mut n = 0;
                for (i, q) in s.call.request.questions.clone().iter().enumerate() {
                    if s.call.answered(i) { continue; }
                    if let Some(o) = q.options.iter().position(|o| o.label.contains("(Recommended)")) { s.call.select(i, o); s.cursor[i] = o; n += 1; }
                }
                self.toast(match n { 0 => "No unanswered question has an agent's pick".to_string(), 1 => "Used the agent's pick for 1 question".to_string(), n => format!("Used the agent's picks for {n} questions") }, n > 0);
            }
            Act::StopChat => s.call.stop_chat(),
            Act::CopyThread => {
                let q = &s.call.request.questions[qi].question;
                let mut md = format!("# {q}\n\n");
                for m in &s.call.threads[qi] { md += &format!("**{}:** {}\n\n", if m.mine { "You" } else { "Assistant" }, m.shown()); }
                cx.write_to_clipboard(ClipboardItem::new_string(md));
                self.toast("Discussion copied as Markdown", true);
            }
            Act::Retry => s.call.retry(qi, &model, &effort),
            Act::ApplyPick => {
                let unapplied = |p: &&huddle_core::Pick| !p.options.iter().all(|o| s.call.q[p.q].picked.contains(o));
                let pick = s.call.threads[qi].iter().rev().filter_map(|m| m.pick.as_ref()).find(unapplied)
                    .or_else(|| s.call.threads.iter().flatten().rev().filter_map(|m| m.pick.as_ref()).find(unapplied)).cloned();
                if let Some(p) = pick {
                    let new: Vec<usize> = p.options.iter().copied().filter(|o| !s.call.q[p.q].picked.contains(o)).collect();
                    let names = |os: &[usize]| os.iter().filter_map(|&o| s.call.request.questions[p.q].options.get(o)).map(|o| crate::view::clean_label(&o.label)).collect::<Vec<_>>().join(", ");
                    let msg = if new.is_empty() { format!("Already selected: {}", names(&p.options)) }
                        else if s.call.multi(p.q) { format!("Added {}", names(&new)) } else { format!("Picked {}", names(&new)) };
                    s.call.apply_pick(&p);
                    s.qi = p.q;
                    if let Some(&o) = p.options.first() { s.cursor[p.q] = o; }
                    self.toast(msg, true);
                }
            }
            Act::Submit if live && s.call.send_back_response().is_some() => { self.hold(true, cx); self.focus_root(window, cx); }
            Act::Submit if live && s.call.answered_count() == 0 => {
                self.toast("Nothing answered yet. Pick an option, or choose Skip all.", false);
            }
            Act::Submit | Act::SkipAll if live => { self.hold(false, cx); self.focus_root(window, cx); }
            Act::SendBackMode if live => {
                self.send_back = !self.send_back;
                if !self.send_back { self.focus_root(window, cx); }
                if self.send_back {
                    let s = &mut self.calls[self.sel];
                    s.call.q[qi].flagged = true;
                    let h = s.ui[qi].reason.clone();
                    h.update(cx, |st, cx| st.focus(window, cx));
                }
            }
            Act::SendBack if live => {
                if !self.send_back { return self.run(Act::SendBackMode, window, cx); }
                let resp = s.call.send_back_response();
                if resp.is_none() { self.toast("Say what is wrong with at least one question", false); cx.notify(); return; }
                self.hold(true, cx);
                self.focus_root(window, cx);
            }
            Act::Flag(i) if live => { s.call.q[i].flagged = !s.call.q[i].flagged; }
            Act::DiscardReasons if live => {
                for (i, u) in s.ui.iter().enumerate() { s.call.q[i].flagged = false; s.call.q[i].reason.clear(); u.reason.update(cx, |st, cx| st.set_value("", window, cx)); }
                self.send_back = false;
                self.toast("Send-back reason discarded", true);
            }
            Act::DraftReason => s.call.draft_reason(qi, &model, &effort),
            Act::Dismiss if !live => { let st = s.call.state; let s = self.calls.remove(self.sel); self.finish_slot(s, if st == CallState::Expired { "Timed out" } else { "Cancelled" }, true); self.toast = None; }
            _ => {}
        }
        self.key_pick = false;
        cx.notify();
    }

    // ---- palette ----

    pub fn open_palette(&mut self, query: &str, window: &mut Window, cx: &mut Context<Self>) {
        let input = cx.new(|cx| InputState::new(window, cx).placeholder("Type a command, an option, a question…"));
        let q = query.to_string();
        input.update(cx, |st, cx| { st.set_value(q, window, cx); st.focus(window, cx); });
        let sub = cx.subscribe_in(&input, window, |this, _, ev: &InputEvent, window, cx| match ev {
            InputEvent::Change => { if let Some(p) = &mut this.palette { p.sel = 0; } cx.notify(); }
            InputEvent::PressEnter { .. } => this.palette_run(window, cx),
            _ => {}
        });
        self.palette = Some(PaletteState { input, sel: 0, born: Instant::now(), scroll: ScrollHandle::new(), _sub: sub });
        cx.notify();
    }

    pub fn palette_matches(&self, cx: &App) -> Vec<(Cmd, Vec<std::ops::Range<usize>>)> {
        let Some(p) = &self.palette else { return vec![] };
        let q = p.input.read(cx).value().to_string();
        let mut v: Vec<(i32, usize, Cmd, Vec<std::ops::Range<usize>>)> = self.commands(cx).into_iter().enumerate()
            .filter_map(|(i, c)| score(&q, &c).map(|(s, h)| (s, i, c, h))).collect();
        if !q.trim().is_empty() { v.sort_by(|a, b| b.0.cmp(&a.0).then(a.1.cmp(&b.1))); }
        v.into_iter().map(|(_, _, c, h)| (c, h)).collect()
    }

    pub fn palette_run(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        let m = self.palette_matches(cx);
        let sel = self.palette.as_ref().map_or(0, |p| p.sel).min(m.len().saturating_sub(1));
        let Some((cmd, _)) = m.into_iter().nth(sel) else { return };
        self.palette = None;
        self.focus_root(window, cx);
        self.run(cmd.act, window, cx);
    }

    pub fn palette_move(&mut self, d: isize, cx: &mut Context<Self>) {
        let n = self.palette_matches(cx).len() as isize;
        if let Some(p) = &mut self.palette { if n > 0 { p.sel = (p.sel as isize + d).rem_euclid(n) as usize; } }
        cx.notify();
    }

    /// Context-aware command list: what you can do right now comes first.
    pub fn commands(&self, cx: &App) -> Vec<Cmd> {
        let mut v = vec![];
        if let Some(s) = self.cur() {
            let c = &s.call;
            let qi = s.qi;
            if c.live() {
                let q = &c.request.questions[qi];
                for (i, o) in q.options.iter().enumerate() {
                    let on = c.q[qi].picked.contains(&i);
                    let verb = if c.multi(qi) { if on { "Unselect" } else { "Select" } } else { "Pick" };
                    v.push(Cmd::new("Answer", format!("{verb} “{}”", crate::view::clean_label(&o.label)), if on { IconName::CircleCheck } else { IconName::ChevronRight }, Act::Pick(i))
                        .keys(DIGITS[i.min(8)]).detail(if o.label.contains("(Recommended)") { format!("Agent's pick · {}", o.description.clone().unwrap_or_default()) } else { o.description.clone().unwrap_or_default() }).on(on));
                }
                let ap = agent_picks_left(c);
                if ap > 0 { v.push(Cmd::new("Answer", format!("Use the agent's picks ({ap} unanswered)"), IconName::Star, Act::AgentPicks).keys("⇧ A")); }
                v.push(Cmd::new("Answer", "Something else…", IconName::Ellipsis, Act::Other).keys("O"));
                if !c.q[qi].picked.is_empty() { v.push(Cmd::new("Answer", "Clear this answer", IconName::Delete, Act::Clear)); }
                if c.threads.iter().flatten().rev().find_map(|m| m.pick.as_ref()).is_some_and(|p| !p.options.iter().all(|o| c.q[p.q].picked.contains(o))) {
                    v.push(Cmd::new("Answer", "Apply the assistant's suggestion", IconName::Star, Act::ApplyPick).keys("A"));
                }
                if self.send_back {
                    v.insert(0, Cmd::new("Send back", "Send back now", IconName::Undo2, Act::SendBack).keys("⌘ ⇧ ↵"));
                    v.insert(1, Cmd::new("Send back", "Cancel send back", IconName::Close, Act::Escape).keys("esc"));
                    if c.can_draft(qi) { v.insert(2, Cmd::new("Send back", "Draft the reason from the discussion", IconName::Bot, Act::DraftReason)); }
                } else {
                    if c.answered_count() > 0 { v.push(Cmd::new("Answer", format!("Submit answers ({} of {})", c.answered_count(), c.q.len()), IconName::CircleCheck, Act::Submit).keys("⌘ ↵")); }
                    v.push(Cmd::new("Answer", "Skip all questions in this call", IconName::ArrowRight, Act::SkipAll));
                    v.push(Cmd::new("Send back", "Send back for rewording…", IconName::Undo2, Act::SendBack).keys("⌘ ⇧ ↵"));
                    if c.send_back_response().is_some() { v.push(Cmd::new("Send back", "Discard the send-back reason", IconName::Delete, Act::DiscardReasons)); }
                }
                if !self.send_back {
                    v.push(Cmd::new("Note", if c.q[qi].note.is_empty() { "Add a note" } else { "Edit the note" }, IconName::FileText, Act::Note).keys("N"));
                    if c.can_draft(qi) { v.push(Cmd::new("Note", "Draft the note from the discussion", IconName::Bot, Act::DraftNote)); }
                    if c.q[qi].note_backup.is_some() { v.push(Cmd::new("Note", "Undo the drafted note", IconName::Undo, Act::UndoDraft)); }
                }
                v.push(Cmd::new("Discuss", "Ask the assistant about this question", IconName::Bot, Act::Chat).keys("/"));
                for (t, ic) in [("Which option would you pick, and why?", IconName::Star), ("What are the risks of each option?", IconName::TriangleAlert)] {
                    v.push(Cmd::new("Discuss", t, ic, Act::Ask(t.into())));
                }
                if !c.threads[qi].is_empty() { v.push(Cmd::new("Discuss", "Copy this discussion", IconName::Copy, Act::CopyThread)); }
                if c.agent_busy() { v.push(Cmd::new("Discuss", "Stop the reply", IconName::Pause, Act::StopChat).keys("⌘ .")); }
            } else {
                v.push(Cmd::new("Call", "Dismiss this call", IconName::Close, Act::Dismiss));
            }
            for i in 0..c.q.len() {
                if i != qi {
                    v.push(Cmd::new("Go to", format!("Question {}: {}", i + 1, c.header(i)), if c.answered(i) { IconName::CircleCheck } else { IconName::ChevronRight }, Act::Question(i))
                        .detail(c.request.questions[i].question.clone()));
                }
            }
        }
        for (i, s) in self.calls.iter().enumerate() {
            if i != self.sel {
                v.push(Cmd::new("Go to", format!("{} — {}", title(&s.call), s.call.repo()), IconName::Inbox, Act::Call(i))
                    .keys(CMD_DIGITS[(s.num - 1).min(8)]).detail(s.call.request.branch.clone()));
            }
        }
        let ended = self.calls.iter().filter(|s| !s.call.live()).count();
        if ended > 0 { v.push(Cmd::new("Call", format!("Clear {ended} ended call{}", if ended == 1 { "" } else { "s" }), IconName::Delete, Act::ClearEnded)); }
        v.push(Cmd::new("View", "Keyboard shortcuts", IconName::Info, Act::Help).keys("?"));
        if self.cur().is_some() { v.push(Cmd::new("View", if self.chat_open { "Hide the discussion" } else { "Show the discussion" }, IconName::PanelRight, Act::ToggleChat).keys("⌘ \\")); }
        v.push(Cmd::new("View", if cx.theme().is_dark() { "Switch to light" } else { "Switch to dark" }, if cx.theme().is_dark() { IconName::Sun } else { IconName::Moon }, Act::Theme).keys("⌘ ⇧ L"));
        for (id, name, desc) in MODELS {
            v.push(Cmd::new("Assistant", format!("Model: {name}"), IconName::Cpu, Act::Model(id)).detail(*desc).on(self.prefs.model == *id));
        }
        for e in EFFORTS {
            v.push(Cmd::new("Assistant", format!("Effort: {e}"), IconName::Settings2, Act::Effort(e)).on(self.prefs.effort == *e));
        }
        v
    }

    // ---- keyboard ----

    /// Capture-phase key handling so ⌘ shortcuts work everywhere and bare keys never steal typing.
    pub fn on_key(&mut self, ev: &KeyDownEvent, window: &mut Window, cx: &mut Context<Self>) {
        let k = &ev.keystroke;
        let m = k.modifiers;
        let key = k.key.as_str();
        let act = if m.platform {
            match (key, m.shift) {
                ("z", false) if self.pending.is_some() && !self.text_focused(window, cx) => Some(Act::Undo),
                ("k", _) => Some(if self.palette.is_some() { Act::Escape } else { Act::Palette }),
                ("enter", false) => Some(Act::Submit),
                ("enter", true) => Some(Act::SendBack),
                ("\\", _) => Some(Act::ToggleChat),
                ("l", true) => Some(Act::Theme),
                (".", _) => Some(Act::StopChat),
                (d, false) if d.len() == 1 && ("1".."=9").contains(&d) => {
                    let n = d.parse::<usize>().unwrap();
                    self.calls.iter().position(|s| s.num == n).map(Act::Call)
                }
                _ => None,
            }
        } else if self.palette.is_some() {
            match key {
                "escape" => Some(Act::Escape),
                "up" => { self.palette_move(-1, cx); cx.stop_propagation(); return; }
                "down" => { self.palette_move(1, cx); cx.stop_propagation(); return; }
                "enter" => { self.palette_run(window, cx); cx.stop_propagation(); return; }
                _ => None,
            }
        } else if key == "escape" {
            Some(Act::Escape)
        } else if self.text_focused(window, cx) || m.control || m.alt {
            None
        } else {
            match key {
                d if d.len() == 1 && ("1".."=9").contains(&d) => { self.key_pick = true; Some(Act::Pick(d.parse::<usize>().unwrap() - 1)) }
                "up" | "k" => Some(Act::Cursor(-1)),
                "down" | "j" => Some(Act::Cursor(1)),
                "space" | "enter" => Some(Act::ToggleCursor),
                "left" => Some(Act::NextQuestion(-1)),
                "right" => Some(Act::NextQuestion(1)),
                "tab" => Some(Act::NextQuestion(if m.shift { -1 } else { 1 })),
                "o" => Some(Act::Other),
                "n" => Some(Act::Note),
                "/" if m.shift => Some(Act::Help),
                "?" => Some(Act::Help),
                "/" => Some(Act::Chat),
                "a" if m.shift => Some(Act::AgentPicks),
                "a" => Some(Act::ApplyPick),
                "x" => Some(Act::Clear),
                _ => None,
            }
        };
        if !matches!(act, Some(Act::Pick(_)) | Some(Act::ToggleCursor)) && self.pending.is_none() { self.gen += 1; }
        if matches!(act, Some(Act::Cursor(_)) | Some(Act::ToggleCursor) | Some(Act::Pick(_)) | Some(Act::NextQuestion(_))) { self.kb_active = true; }
        if let Some(a) = act {
            cx.stop_propagation();
            self.run(a, window, cx);
        }
    }
}

pub const DIGITS: [&str; 9] = ["1", "2", "3", "4", "5", "6", "7", "8", "9"];
pub const CMD_DIGITS: [&str; 9] = ["⌘ 1", "⌘ 2", "⌘ 3", "⌘ 4", "⌘ 5", "⌘ 6", "⌘ 7", "⌘ 8", "⌘ 9"];

/// Unanswered questions that have an option the agent marked "(Recommended)".
pub fn agent_picks_left(c: &Call) -> usize {
    c.request.questions.iter().enumerate().filter(|(i, q)| !c.answered(*i) && q.options.iter().any(|o| o.label.contains("(Recommended)"))).count()
}

/// The call's task title, or its first question's header when the session has no title.
pub fn title(c: &Call) -> String { if c.request.title.is_empty() { format!("{} · {}", c.header(0), c.repo()) } else { c.request.title.clone() } }

pub fn label_of(model: &str) -> String {
    MODELS.iter().find(|m| m.0 == model).map_or(model.to_string(), |m| m.1.to_string())
}

impl Huddle {
    /// Named UI states for screenshots (`--shot <state>`).
    pub fn preset(&mut self, state: &str, window: &mut Window, cx: &mut Context<Self>) {
        match state {
            "single" => { self.calls.drain(..2); self.calls[0].born = Instant::now() - Duration::from_secs(5); }
            "preview" => { self.run(Act::Pick(0), window, cx); }
            "multi" => { self.sel = 1; self.run(Act::Question(1), window, cx); self.run(Act::Pick(0), window, cx); self.run(Act::Pick(2), window, cx); }
            "chat" => { self.run(Act::Ask("Which option would you pick, and why?".into()), window, cx); }
            "palette" => { self.run(Act::Pick(0), window, cx); self.open_palette("", window, cx); }
            "review" => {
                self.sel = 0;
                self.run(Act::Pick(0), window, cx);
                self.run(Act::Question(1), window, cx);
                self.run(Act::Pick(1), window, cx);
                self.run(Act::Note, window, cx);
                self.focus_root(window, cx);
            }
            "sendback" => { self.run(Act::SendBackMode, window, cx); }
            _ => {}
        }
        for s in &mut self.calls { s.born = Instant::now() - Duration::from_secs(5); }
    }
}
