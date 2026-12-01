use gpui_component::IconName;

/// Every user-facing action. Keys, buttons and the ⌘K palette all go through `Huddle::run`.
#[derive(Clone, Debug, PartialEq)]
pub enum Act {
    Pick(usize),
    Other,
    Clear,
    Cursor(isize),
    ToggleCursor,
    Question(usize),
    NextQuestion(isize),
    Call(usize),
    Note,
    DraftNote,
    UndoDraft,
    Chat,
    ToggleChat,
    Ask(String),
    StopChat,
    Retry,
    CopyThread,
    ApplyPick,
    AgentPicks,
    Submit,
    SkipAll,
    SendBackMode,
    SendBack,
    Flag(usize),
    DraftReason,
    DiscardReasons,
    Model(&'static str),
    Effort(&'static str),
    Theme,
    Dismiss,
    Palette,
    ClearEnded,
    Help,
    Undo,
    Escape,
}

pub struct Cmd {
    pub group: &'static str,
    pub label: String,
    pub detail: String,
    pub keys: &'static str,
    pub icon: IconName,
    pub act: Act,
    pub on: bool,
}

impl Cmd {
    pub fn new(group: &'static str, label: impl Into<String>, icon: IconName, act: Act) -> Self {
        Cmd { group, label: label.into(), detail: String::new(), keys: "", icon, act, on: false }
    }
    pub fn keys(mut self, k: &'static str) -> Self { self.keys = k; self }
    pub fn detail(mut self, d: impl Into<String>) -> Self { self.detail = d.into(); self }
    pub fn on(mut self, on: bool) -> Self { self.on = on; self }
}

/// Subsequence match of `query` in `label` (falling back to group/detail). Higher is better.
/// Returns the byte ranges of matched label characters for highlighting.
pub fn score(query: &str, cmd: &Cmd) -> Option<(i32, Vec<std::ops::Range<usize>>)> {
    let q: Vec<char> = query.to_lowercase().chars().filter(|c| !c.is_whitespace()).collect();
    if q.is_empty() { return Some((0, vec![])); }
    if let Some(r) = subseq(&q, &cmd.label) { return Some(r); }
    let hay = format!("{} {}", cmd.group, cmd.detail);
    subseq(&q, &hay).map(|(s, _)| (s - 40, vec![]))
}

fn subseq(q: &[char], text: &str) -> Option<(i32, Vec<std::ops::Range<usize>>)> {
    let mut hits = Vec::new();
    let mut qi = 0;
    let mut score = 0;
    let mut prev: Option<usize> = None;
    let mut prev_char = ' ';
    for (ci, (bi, ch)) in text.char_indices().enumerate() {
        let starts_word = !prev_char.is_alphanumeric() || (ch.is_uppercase() && prev_char.is_lowercase());
        let continues = prev == Some(ci.wrapping_sub(1));
        if qi < q.len() && ch.to_lowercase().next() == Some(q[qi]) && (qi == 0 || continues || starts_word) {
            score += 1;
            if prev == Some(ci.wrapping_sub(1)) { score += 4; }
            if !prev_char.is_alphanumeric() { score += 6; }
            hits.push(bi..bi + ch.len_utf8());
            prev = Some(ci);
            qi += 1;
        }
        prev_char = ch;
    }
    (qi == q.len()).then(|| (score * 10 - text.chars().count() as i32, merge(hits)))
}

fn merge(r: Vec<std::ops::Range<usize>>) -> Vec<std::ops::Range<usize>> {
    let mut out: Vec<std::ops::Range<usize>> = Vec::new();
    for x in r {
        match out.last_mut() { Some(l) if l.end == x.start => l.end = x.end, _ => out.push(x) }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn ranks_word_starts() {
        let a = Cmd::new("Answer", "Submit answers", IconName::Check, Act::Submit);
        let b = Cmd::new("Answer", "Send back", IconName::Undo, Act::SendBackMode);
        let (sa, ha) = score("sub", &a).unwrap();
        assert_eq!(ha, vec![0..3]);
        assert!(score("sb", &b).is_some());
        assert!(score("zzz", &a).is_none());
        assert!(sa > score("sb", &a).map(|x| x.0).unwrap_or(i32::MIN));
        assert!(score("answer", &b).is_some(), "falls back to the group");
    }
}
