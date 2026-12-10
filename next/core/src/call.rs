use crate::agent::{AgentEvent, SideAgent, Sink};
use crate::server::Replier;
use crate::wire::{Request, Response};
use std::collections::{BTreeSet, HashMap};
use std::time::{SystemTime, UNIX_EPOCH};

pub const SKIPPED: &str = "(skipped: the user chose not to answer this question)";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CallState { Pending, Answered, SentBack, Expired, Cancelled }

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Pick { pub q: usize, pub options: Vec<usize> }

#[derive(Clone, Debug)]
pub struct ChatMsg {
    pub mine: bool,
    pub text: String,
    pub time: SystemTime,
    pub live: bool,
    pub failed: bool,
    /// Tool the assistant is running right now ("Reading the main conversation").
    pub tool: Option<String>,
    /// Parsed from a trailing `PICK:` line once the reply is done; the line is cut from `text`.
    pub pick: Option<Pick>,
}

impl ChatMsg {
    fn new(mine: bool, text: String, live: bool) -> Self {
        ChatMsg { mine, text, time: SystemTime::now(), live, failed: false, tool: None, pick: None }
    }
    /// Text to render: while streaming, a partial `PICK:` line is hidden.
    pub fn shown(&self) -> &str {
        if !self.live { return &self.text; }
        let start = self.text.rfind('\n').map_or(0, |i| i + 1);
        let tail = self.text[start..].trim_start().to_uppercase();
        let pickish = !tail.is_empty() && ("PICK:".starts_with(tail.as_str()) || tail.starts_with("PICK:"));
        if pickish { self.text[..start].trim_end() } else { &self.text }
    }
}

#[derive(Clone, Debug, Default)]
pub struct QState {
    pub picked: BTreeSet<usize>,
    pub other: String,
    pub note: String,
    /// The note was written by the assistant and not edited since; `note_backup` undoes it.
    pub drafted: bool,
    pub note_backup: Option<String>,
    pub drafting: bool,
    pub flagged: bool,
    pub reason: String,
}

/// Something worth a toast.
#[derive(Clone, Debug, PartialEq)]
pub enum Notice { Info(String), Unread { q: usize } }

pub struct Call {
    pub id: u64,
    pub request: Request,
    pub arrived: SystemTime,
    pub state: CallState,
    pub q: Vec<QState>,
    pub threads: Vec<Vec<ChatMsg>>,
    reply: Option<Replier>,
    agent: Option<SideAgent>,
    resume: Option<String>,
    sink: Option<Sink>,
    next_req: u64,
    /// request id → (question, kind, index of the reply bubble for chat)
    reqs: HashMap<u64, (usize, &'static str, usize)>,
    buffers: HashMap<u64, String>,
}

pub fn now_secs() -> i64 { SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs() as i64).unwrap_or(0) }

impl Call {
    pub fn new(id: u64, request: Request, reply: Option<Replier>) -> Self {
        let n = request.questions.len();
        Call { id, request, arrived: SystemTime::now(), state: CallState::Pending, q: vec![QState::default(); n],
               threads: vec![Vec::new(); n], reply, agent: None, resume: None, sink: None,
               next_req: 0, reqs: HashMap::new(), buffers: HashMap::new() }
    }

    /// The UI passes a sink that hops agent events onto its own loop and back into `handle`.
    pub fn set_agent_sink(&mut self, sink: Sink) { self.sink = Some(sink) }

    pub fn live(&self) -> bool { self.state == CallState::Pending }
    pub fn header(&self, i: usize) -> String {
        self.request.questions[i].header.clone().filter(|h| !h.is_empty()).unwrap_or(format!("Question {}", i + 1))
    }
    pub fn multi(&self, i: usize) -> bool { self.request.questions[i].multi_select == Some(true) }
    /// The option index that stands for the free-text "Something else" choice.
    pub fn other_index(&self, i: usize) -> usize { self.request.questions[i].options.len() }
    pub fn repo(&self) -> String {
        std::path::Path::new(&self.request.cwd).file_name().map(|f| f.to_string_lossy().into()).unwrap_or_default()
    }
    pub fn session_name(&self) -> String { if self.request.title.is_empty() { self.repo() } else { self.request.title.clone() } }
    pub fn short_id(&self) -> String { format!("#{}", self.request.session_id.chars().take(6).collect::<String>()) }
    pub fn remaining_secs(&self) -> i64 { (self.request.deadline - now_secs()).max(0) }
    /// 0.0 … 1.0 of the hour-ish window left, for countdown rings.
    pub fn remaining_frac(&self) -> f32 {
        let start = self.arrived.duration_since(UNIX_EPOCH).map(|d| d.as_secs() as i64).unwrap_or(0);
        let total = (self.request.deadline - start).max(1) as f32;
        (self.remaining_secs() as f32 / total).clamp(0.0, 1.0)
    }

    pub fn select(&mut self, i: usize, oi: usize) {
        if self.multi(i) {
            if !self.q[i].picked.insert(oi) { self.q[i].picked.remove(&oi); }
        } else {
            self.q[i].picked = BTreeSet::from([oi]);
        }
    }
    pub fn clear(&mut self, i: usize) { self.q[i].picked.clear(); self.q[i].other.clear(); }

    pub fn answer_text(&self, i: usize) -> String {
        let opts = &self.request.questions[i].options;
        let mut parts: Vec<String> = self.q[i].picked.iter().filter(|&&o| o < opts.len()).map(|&o| opts[o].label.clone()).collect();
        let other = self.q[i].other.trim();
        if self.q[i].picked.contains(&self.other_index(i)) && !other.is_empty() { parts.push(other.to_string()); }
        parts.join(", ")
    }
    pub fn answered(&self, i: usize) -> bool { !self.answer_text(i).is_empty() }
    pub fn answered_count(&self) -> usize { (0..self.q.len()).filter(|&i| self.answered(i)).count() }

    pub fn answer_response(&self) -> Response {
        let mut answers = HashMap::new();
        let mut notes = HashMap::new();
        for (i, question) in self.request.questions.iter().enumerate() {
            let a = self.answer_text(i);
            answers.insert(question.question.clone(), if a.is_empty() { SKIPPED.into() } else { a });
            let n = self.q[i].note.trim();
            if !n.is_empty() { notes.insert(question.question.clone(), HashMap::from([("notes".to_string(), n.to_string())])); }
        }
        Response { kind: "answer".into(), answers: Some(answers), annotations: Some(notes), reason: None }
    }

    /// None until at least one flagged question has a reason.
    pub fn send_back_response(&self) -> Option<Response> {
        let mut b = String::new();
        let mut kept = Vec::new();
        for (i, question) in self.request.questions.iter().enumerate() {
            let reason = self.q[i].reason.trim();
            if self.q[i].flagged && !reason.is_empty() {
                b += &format!("Question: {}\nWhat is wrong with it: {reason}\n\n", question.question);
            } else if self.answered(i) {
                kept.push(format!("- {} → {}", question.question, self.answer_text(i)));
            }
        }
        if b.is_empty() { return None; }
        if !kept.is_empty() {
            b += &format!("The user's answers to the other questions, to keep when you ask again:\n{}\n", kept.join("\n"));
        }
        Some(Response { kind: "reframe".into(), answers: None, annotations: None, reason: Some(b) })
    }

    /// Sends the answers to the hook. False if the hook has gone or the call is not live.
    pub fn submit(&mut self) -> bool {
        self.tick();
        if !self.live() { return false; }
        let ok = self.reply.as_ref().map_or(true, |r| r.send(&self.answer_response()));
        self.finish(CallState::Answered);
        ok
    }
    pub fn send_back(&mut self) -> bool {
        self.tick();
        let Some(resp) = self.send_back_response().filter(|_| self.live()) else { return false };
        let ok = self.reply.as_ref().map_or(true, |r| r.send(&resp));
        self.finish(CallState::SentBack);
        ok
    }
    /// The hook went away, or the deadline passed (`tick`).
    pub fn cancel(&mut self) { if self.live() { self.finish(CallState::Cancelled) } }
    /// Call once a second; true when the call just expired.
    pub fn tick(&mut self) -> bool {
        if self.live() && self.remaining_secs() == 0 { self.finish(CallState::Expired); return true; }
        false
    }
    fn finish(&mut self, s: CallState) {
        self.state = s;
        // Closing an unanswered connection lets the hook fall back to Claude Code's own dialog at once.
        self.reply = None;
        self.stop_agent();
    }

    // ---- side agent ----

    pub fn agent_busy(&self) -> bool { !self.reqs.is_empty() }

    fn ask(&mut self, qi: usize, kind: &'static str, text: String, model: &str, effort: &str) -> bool {
        if self.agent.as_ref().is_some_and(|a| a.model != model || a.effort != effort) {
            self.resume = self.agent.as_ref().map(|a| a.session_id());
            self.agent = None;
        }
        if self.agent.is_none() {
            let Some(sink) = self.sink.clone() else { return false };
            self.agent = SideAgent::start(&self.request, model, effort, self.resume.clone(), sink);
        }
        let Some(a) = self.agent.as_mut() else { return false };
        let id = self.next_req;
        self.next_req += 1;
        let bubble = self.threads[qi].len().saturating_sub(1);
        self.reqs.insert(id, (qi, kind, bubble));
        a.send(id, &text);
        true
    }

    pub fn send_chat(&mut self, qi: usize, text: &str, model: &str, effort: &str) {
        let t = text.trim();
        if !self.live() || t.is_empty() { return; }
        self.threads[qi].push(ChatMsg::new(true, t.into(), false));
        let is_note = t.starts_with("/note") || t.to_lowercase().starts_with("note:");
        let tag = format!("[Q{}: {}] {t}", qi + 1, self.header(qi));
        if is_note {
            self.q[qi].drafting = true;
            if !self.ask(qi, "note", tag, model, effort) { self.fail(qi, "note", "Could not start the assistant. Is the claude command installed?"); }
            return;
        }
        self.threads[qi].push(ChatMsg::new(false, String::new(), true));
        if !self.ask(qi, "chat", tag, model, effort) { self.fail(qi, "chat", "Could not start the assistant. Is the claude command installed?"); }
    }

    pub fn can_draft(&self, qi: usize) -> bool {
        self.live() && !self.q[qi].drafting && !self.threads[qi].is_empty() && !self.threads[qi].last().is_some_and(|m| m.live)
    }

    pub fn draft_note(&mut self, qi: usize, model: &str, effort: &str) {
        if !self.can_draft(qi) { return; }
        self.q[qi].drafting = true;
        let ans = self.answer_text(qi);
        let text = format!("[DRAFT NOTE Q{}: {}] (user's current answer: {}) Write the note.", qi + 1, self.header(qi), if ans.is_empty() { "none yet".into() } else { ans });
        if !self.ask(qi, "note", text, model, effort) { self.fail(qi, "note", "Could not start the assistant."); }
    }

    pub fn draft_reason(&mut self, qi: usize, model: &str, effort: &str) {
        if !self.can_draft(qi) { return; }
        self.q[qi].drafting = true;
        let text = format!("[DRAFT REASON Q{}: {}] Write why question {} should be asked differently.", qi + 1, self.header(qi), qi + 1);
        if !self.ask(qi, "reason", text, model, effort) { self.fail(qi, "reason", "Could not start the assistant."); }
    }

    pub fn undo_draft(&mut self, qi: usize) {
        if let Some(old) = self.q[qi].note_backup.take() { self.q[qi].note = old; self.q[qi].drafted = false; }
    }
    /// Call when the user types in the note.
    pub fn note_typed(&mut self, qi: usize) { self.q[qi].drafted = false; self.q[qi].note_backup = None; }

    /// Retries the last user message of a thread whose reply failed.
    pub fn retry(&mut self, qi: usize, model: &str, effort: &str) {
        if !self.live() { return; }
        let th = &mut self.threads[qi];
        if !th.last().is_some_and(|m| m.failed) { return; }
        th.pop();
        let Some(last) = th.pop().filter(|m| m.mine) else { return };
        self.send_chat(qi, &last.text, model, effort);
    }

    /// Stops the reply being written; the next message resumes the same conversation.
    pub fn stop_chat(&mut self) {
        self.stop_agent();
        for k in 0..self.threads.len() {
            if let Some(last) = self.threads[k].last_mut().filter(|m| m.live) {
                last.live = false;
                last.tool = None;
                last.text += if last.text.is_empty() { "(stopped)" } else { "\n\n(stopped)" };
            }
            self.q[k].drafting = false;
        }
    }

    fn stop_agent(&mut self) {
        if let Some(a) = self.agent.take() { self.resume = Some(a.session_id()); }
        self.reqs.clear();
        self.buffers.clear();
    }

    pub fn apply_pick(&mut self, p: &Pick) {
        if !self.live() || p.q >= self.q.len() { return; }
        if self.multi(p.q) {
            for &o in &p.options { self.q[p.q].picked.insert(o); }
        } else if let Some(&o) = p.options.first() {
            self.q[p.q].picked = BTreeSet::from([o]);
        }
    }

    fn fail(&mut self, qi: usize, kind: &str, text: &str) -> Option<Notice> {
        self.fail_at(qi, kind, self.threads[qi].len().saturating_sub(1), text)
    }

    fn fail_at(&mut self, qi: usize, kind: &str, bubble: usize, text: &str) -> Option<Notice> {
        self.q[qi].drafting = false;
        if kind == "chat" {
            if let Some(last) = self.threads[qi].get_mut(bubble).filter(|m| m.live) {
                last.text = text.into(); last.live = false; last.failed = true; last.tool = None;
                return None;
            }
        }
        Some(Notice::Info(text.into()))
    }

    /// Feed an agent event back in (on the UI thread). Returns a notice for a toast, if any.
    pub fn handle(&mut self, req: u64, ev: AgentEvent) -> Option<Notice> {
        let &(qi, kind, bubble) = self.reqs.get(&req)?;
        match (kind, ev) {
            ("chat", AgentEvent::Delta(t)) => {
                if let Some(m) = self.threads[qi].get_mut(bubble).filter(|m| m.live) { m.text += &t; m.tool = None; }
                None
            }
            ("chat", AgentEvent::Tool(t)) => {
                if let Some(m) = self.threads[qi].get_mut(bubble).filter(|m| m.live) { m.tool = Some(t); }
                None
            }
            ("chat", AgentEvent::Done) => {
                self.reqs.remove(&req);
                let counts: Vec<usize> = self.request.questions.iter().map(|q| q.options.len()).collect();
                if let Some(m) = self.threads[qi].get_mut(bubble).filter(|m| m.live) {
                    m.live = false;
                    m.tool = None;
                    let (body, pick) = split_pick(&m.text, &counts);
                    m.text = body;
                    m.pick = pick;
                }
                Some(Notice::Unread { q: qi })
            }
            (_, AgentEvent::Error(t)) => {
                self.reqs.remove(&req);
                self.fail_at(qi, kind, bubble, &t)
            }
            (_, AgentEvent::Delta(t)) => { *self.buffers.entry(req).or_default() += &t; None }
            (_, AgentEvent::Tool(_)) => None,
            (_, AgentEvent::Done) => {
                self.reqs.remove(&req);
                self.finish_draft(req, qi, kind)
            }
        }
    }

    fn finish_draft(&mut self, req: u64, qi: usize, kind: &str) -> Option<Notice> {
        let out = self.buffers.remove(&req).unwrap_or_default().trim().to_string();
        self.q[qi].drafting = false;
        let last = out.lines().last().unwrap_or("").trim_matches(|c: char| "`.*_ ".contains(c));
        if out.is_empty() || last == "NONE" {
            return Some(Notice::Info(if kind == "reason" { "Nothing in the discussion says what is wrong with the question." } else { "Nothing to pass on from this discussion yet." }.into()));
        }
        if kind == "reason" {
            self.q[qi].reason = out;
        } else {
            self.q[qi].note_backup = Some(std::mem::take(&mut self.q[qi].note));
            self.q[qi].note = out;
            self.q[qi].drafted = true;
        }
        None
    }
}

impl Drop for Call {
    fn drop(&mut self) { self.stop_agent() }
}

/// Takes the last `PICK: Qn 1,3` line out of a reply (models sometimes put it mid-text) and drops any
/// other PICK lines. `counts[q]` = options in question q.
pub fn split_pick(text: &str, counts: &[usize]) -> (String, Option<Pick>) {
    let is_pick = |l: &str| l.trim().trim_matches('`').to_uppercase().starts_with("PICK:");
    let Some(last) = text.lines().filter(|l| is_pick(l)).last() else { return (text.to_string(), None) };
    let body = text.lines().filter(|l| !is_pick(l)).collect::<Vec<_>>().join("\n").trim().to_string();
    let last = last.trim().trim_matches('`');
    let parts: Vec<&str> = last[5..].split_whitespace().collect();
    let [qs, opts] = parts[..] else { return (body, None) };
    let Some(n) = qs.strip_prefix(['Q', 'q']).and_then(|n| n.parse::<usize>().ok()).filter(|n| (1..=counts.len()).contains(n)) else { return (body, None) };
    // Options are numbered from 1; letters (a = 1) are still accepted from older prompts.
    let options: Vec<usize> = opts.split(',').map(|o| o.trim().to_lowercase()).filter_map(|o| match o.parse::<usize>() {
        Ok(k) => k.checked_sub(1),
        Err(_) => o.chars().next().filter(|c| c.is_ascii_lowercase()).map(|c| c as usize - 97),
    }).filter(|&o| o < counts[n - 1]).collect();
    (body, (!options.is_empty()).then_some(Pick { q: n - 1, options }))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::fixtures::demo_requests;

    #[test]
    fn pick_parsing() {
        assert_eq!(split_pick("Go with b.\nPICK: Q2 b", &[2, 3]), ("Go with b.".into(), Some(Pick { q: 1, options: vec![1] })));
        assert_eq!(split_pick("x\nPICK: Q1 a,c", &[3]).1, Some(Pick { q: 0, options: vec![0, 2] }));
        assert_eq!(split_pick("x\nPICK: Q1 1,3", &[3]).1, Some(Pick { q: 0, options: vec![0, 2] }));
        assert_eq!(split_pick("x\nPICK: Q1 0", &[3]).1, None);
        assert_eq!(split_pick("Go with 2.\nPICK: Q1 2\nBecause it is simpler.", &[3]), ("Go with 2.\nBecause it is simpler.".into(), Some(Pick { q: 0, options: vec![1] })));
        assert_eq!(split_pick("x\nPICK: Q9 a", &[3]).1, None);
        assert_eq!(split_pick("no pick here", &[3]), ("no pick here".into(), None));
    }

    #[test]
    fn answers_and_send_back() {
        let req = demo_requests().remove(0);
        let mut c = Call::new(1, req, None);
        c.select(0, 1);
        c.q[0].note = "because".into();
        let r = c.answer_response();
        let q0 = &c.request.questions[0].question;
        assert_eq!(r.answers.as_ref().unwrap()[q0], c.request.questions[0].options[1].label);
        assert_eq!(r.annotations.as_ref().unwrap()[q0]["notes"], "because");
        let q1 = &c.request.questions[1].question;
        assert_eq!(r.answers.as_ref().unwrap()[q1], SKIPPED);
        let oi = c.other_index(1);
        c.select(1, oi);
        c.q[1].other = "my own".into();
        assert_eq!(c.answer_text(1), "my own");
        assert!(c.send_back_response().is_none());
        c.q[0].flagged = true;
        c.q[0].reason = "wrong premise".into();
        let sb = c.send_back_response().unwrap();
        assert!(sb.reason.unwrap().contains("wrong premise"));
    }

    #[test]
    fn mixed_send_back_keeps_answers_and_returns_reasons() {
        let mut c = Call::new(1, demo_requests().remove(1), None);
        assert!(c.request.questions.len() >= 3);
        c.select(0, 0);
        c.q[1].flagged = true;
        c.q[1].reason = "ask about the real constraint".into();
        let r = c.send_back_response().unwrap();
        assert_eq!(r.kind, "reframe");
        assert!(r.answers.is_none() && r.annotations.is_none());
        let text = r.reason.unwrap();
        let (q0, q1, q2) = (&c.request.questions[0].question, &c.request.questions[1].question, &c.request.questions[2].question);
        assert!(text.contains(&format!("Question: {q1}\nWhat is wrong with it: ask about the real constraint")));
        assert!(text.contains(&format!("- {q0} → {}", c.answer_text(0))), "the answered one is kept");
        assert!(!text.contains(q2.as_str()), "an untouched question is left out");
        assert!(c.send_back());
        assert_eq!(c.state, CallState::SentBack);
    }

    #[test]
    fn streaming_hides_partial_pick() {
        let mut m = ChatMsg::new(false, "answer\nPIC".into(), true);
        assert_eq!(m.shown(), "answer");
        m.live = false;
        assert_eq!(m.shown(), "answer\nPIC");
    }
}
