use crate::app::{label_of, Huddle, Slot, DIGITS};
use crate::palette::Act;
use crate::theme::{pal, Pal, MONO_FONT, UI_FONT};
use gpui::prelude::FluentBuilder;
use gpui::*;
use gpui_component::input::{Input, Textarea};
use gpui_component::spinner::Spinner;
use gpui_component::text::TextView;
use gpui_component::{h_flex, v_flex, ActiveTheme, Icon, IconName, Sizable};
use huddle_core::{CallState, ChatMsg};
use std::time::Duration;

fn icon(name: IconName, size: f32, color: Hsla) -> Icon { Icon::new(name).with_size(px(size)).text_color(color) }

fn ease() -> impl Fn(f32) -> f32 { ease_out_quint() }

/// Small keycap hint: "⌘ ↵" renders as two caps.
fn keys(p: &Pal, k: &str, on_accent: bool) -> Div {
    h_flex().gap(px(3.)).children(k.split(' ').filter(|s| !s.is_empty()).map(|c| {
        div().min_w(px(18.)).h(px(18.)).px(px(4.)).flex().items_center().justify_center().rounded(px(4.))
            .text_size(px(11.)).font_weight(FontWeight::MEDIUM).line_height(px(18.))
            .map(|d| if on_accent {
                d.bg(p.accent_fg.opacity(0.16)).text_color(p.accent_fg)
            } else {
                d.bg(p.surface).border_1().border_color(p.border).text_color(p.muted)
            })
            .child(c.to_string())
    }))
}

/// Countdown ring: drains as the deadline approaches.
fn ring(frac: f32, col: Hsla, track: Hsla, size: f32) -> impl IntoElement {
    canvas(|_, _, _| (), move |b, _, window, _| {
        let r = b.size.width.min(b.size.height) / 2. - px(1.5);
        let c = b.center();
        let mut t = PathBuilder::stroke(px(2.));
        t.move_to(point(c.x, c.y - r));
        t.arc_to(point(r, r), px(0.), false, true, point(c.x, c.y + r));
        t.arc_to(point(r, r), px(0.), false, true, point(c.x, c.y - r));
        if let Ok(p) = t.build() { window.paint_path(p, track); }
        if frac > 0.002 {
            let ang = frac.min(0.9999) * std::f32::consts::TAU;
            let end = point(c.x + r * ang.sin(), c.y - r * ang.cos());
            let mut a = PathBuilder::stroke(px(2.));
            a.move_to(point(c.x, c.y - r));
            a.arc_to(point(r, r), px(0.), frac > 0.5, true, end);
            if let Ok(p) = a.build() { window.paint_path(p, col); }
        }
    }).size(px(size)).flex_none()
}

/// What a reply shows: never a raw `PICK:` line, and while streaming no half-open `**` or `` ` ``.
fn chat_text(s: &str, live: bool) -> String {
    let mut out: String = s.lines().filter(|l| !l.trim().trim_matches('`').to_uppercase().starts_with("PICK:")).collect::<Vec<_>>().join("\n");
    if live {
        let last = out.rfind('\n').map_or(0, |i| i + 1);
        let tail = out[last..].to_string();
        let mut cut = tail.len();
        if tail.matches("**").count() % 2 == 1 { cut = cut.min(tail.rfind("**").unwrap()); }
        if tail.matches('`').count() % 2 == 1 && !tail.trim_start().starts_with("```") { cut = cut.min(tail.rfind('`').unwrap()); }
        out.truncate(last + cut);
    }
    out
}

/// `code` spans in plain text: backticks dropped, the span tinted like the code blocks.
fn inline_code(text: &str, p: &Pal) -> StyledText {
    let mut out = String::new();
    let mut spans = vec![];
    for (i, part) in text.split('`').enumerate() {
        let start = out.len();
        out.push_str(part);
        if i % 2 == 1 && !part.is_empty() {
            spans.push((start..out.len(), HighlightStyle { background_color: Some(p.fg.opacity(0.07)), font_weight: Some(FontWeight::MEDIUM), ..Default::default() }));
        }
    }
    StyledText::new(out).with_highlights(spans)
}

fn chat_w(vw: Pixels, custom: Option<f32>) -> f32 {
    let max = (f32::from(vw) - 480.).max(300.);
    custom.map_or(if vw < px(1100.) { 340. } else { 400. }, |w| w.clamp(300., max))
}

fn hour_frac(c: &huddle_core::Call) -> f32 { if c.live() { (c.remaining_secs() as f32 / 3600.).clamp(0.02, 1.) } else { 0. } }

fn ring_track(p: &Pal, c: &huddle_core::Call) -> Hsla { if c.live() && c.remaining_secs() < 300 { p.amber.opacity(0.3) } else { p.border } }

fn ring_color(p: &Pal, c: &huddle_core::Call) -> Hsla {
    let s = c.remaining_secs();
    if !c.live() || s <= 0 { p.red } else if s < 300 { p.amber } else { p.accent }
}

/// Option labels often end in "(Recommended)"; the chip says that instead.
pub fn clean_label(l: &str) -> String { l.replace(" (Recommended)", "").replace("(Recommended)", "").trim().to_string() }

fn mins(secs: i64) -> String {
    if secs <= 0 { "expired".into() } else if secs < 60 { format!("{secs}s") } else { format!("{} min", (secs + 59) / 60) }
}

fn time_color(p: &Pal, secs: i64, state: CallState) -> Hsla {
    if state != CallState::Pending || secs <= 0 { p.red } else if secs < 300 { p.amber } else { p.muted }
}

enum Seg { Md(String), Code { lang: String, lines: Vec<String> } }

fn segments(s: &str) -> Vec<Seg> {
    let mut out = vec![];
    let mut md = String::new();
    let mut code: Option<(String, Vec<String>)> = None;
    for line in s.lines() {
        let fence = line.trim_start().starts_with("```");
        match (&mut code, fence) {
            (None, true) => {
                if !md.trim().is_empty() { out.push(Seg::Md(std::mem::take(&mut md))); }
                md.clear();
                code = Some((line.trim_start().trim_start_matches('`').trim().to_string(), vec![]));
            }
            (Some(_), true) => { let (lang, lines) = code.take().unwrap(); out.push(Seg::Code { lang, lines }); }
            (Some((_, l)), false) => l.push(line.to_string()),
            (None, false) => { md.push_str(line); md.push('\n'); }
        }
    }
    if let Some((lang, lines)) = code { out.push(Seg::Code { lang, lines }); }
    if !md.trim().is_empty() { out.push(Seg::Md(md)); }
    out
}

type Spans = Vec<(std::ops::Range<usize>, HighlightStyle)>;

thread_local! {
    static HL_CACHE: std::cell::RefCell<std::collections::HashMap<(String, String, bool), std::rc::Rc<Spans>>> = Default::default();
}

/// Tree-sitter colours for a code block, cached per (language, text, theme) so repaints never re-parse.
fn highlight(lang: &str, text: &str, cx: &App) -> std::rc::Rc<Spans> {
    let key = (lang.to_string(), text.to_string(), cx.theme().is_dark());
    if let Some(h) = HL_CACHE.with(|c| c.borrow().get(&key).cloned()) { return h; }
    let lang_name = match lang { "ts" => "typescript", "js" => "javascript", "rs" => "rust", "py" => "python", "sh" | "shell" | "zsh" => "bash", "yml" => "yaml", l => l };
    let mut hl = gpui_component::highlighter::SyntaxHighlighter::new(lang_name);
    let rope = gpui_component::Rope::from(text);
    hl.update(None, &rope, None);
    let spans = std::rc::Rc::new(hl.styles(&(0..text.len()), &*cx.theme().highlight_theme));
    HL_CACHE.with(|c| { let mut c = c.borrow_mut(); if c.len() > 256 { c.clear(); } c.insert(key, spans.clone()); });
    spans
}

/// Code, diffs and ASCII art: mono, never wrapped, scrolls sideways.
fn code_block(p: &Pal, id: SharedString, lang: &str, lines: &[String], wrap: bool, cx: &App) -> impl IntoElement {
    let diff = lang == "diff";
    let joined = lines.join("\n");
    let spans = if diff || lang.is_empty() { std::rc::Rc::new(vec![]) } else { highlight(lang, &joined, cx) };
    let mut offset = 0;
    let lines: Vec<(String, Spans)> = lines.iter().map(|l| {
        let (a, b) = (offset, offset + l.len());
        offset = b + 1;
        let own = spans.iter().filter(|(r, _)| r.start < b && r.end > a).map(|(r, st)| (r.start.max(a) - a..r.end.min(b) - a, *st)).collect();
        (l.clone(), own)
    }).collect();
    let (green, red, gs, rs, fg) = (p.green, p.red, p.green_soft, p.red_soft, p.fg);
    v_flex().w_full().rounded(px(8.)).bg(p.code_bg).border_1().border_color(p.border).overflow_hidden()
        .when(!lang.is_empty(), |d| d.child(div().px(px(12.)).pt(px(8.)).text_size(px(11.)).text_color(p.faint).child(lang.to_string())))
        .child(div().id(id).w_full().overflow_x_scroll().child(
            v_flex().py(px(10.)).font_family(MONO_FONT).text_size(px(12.5)).line_height(px(19.)).map(|d| if wrap { d.w_full() } else { d.flex_none() })
                .children(lines.into_iter().map(move |(l, own)| {
                    let body = if l.is_empty() { StyledText::new(" ") } else { StyledText::new(l.clone()).with_highlights(own) };
                    let line = div().px(px(12.)).text_color(fg).child(body);
                    let line = if wrap { line.w_full() } else { line.whitespace_nowrap().flex_none() };
                    if diff && l.starts_with('+') { line.bg(gs).text_color(green) }
                    else if diff && l.starts_with('-') { line.bg(rs).text_color(red) }
                    else { line }
                })),
        ))
}

/// `live`: still streaming — code is shown plain until the reply ends, so tree-sitter never re-parses per delta.
fn rich(p: &Pal, id: String, text: &str, size: f32, live: bool, cx: &App) -> Div {
    v_flex().gap(px(10.)).text_size(px(size)).line_height(relative(1.5)).children(segments(text).into_iter().enumerate().map(|(i, s)| match s {
        Seg::Md(m) => div().child(TextView::markdown(SharedString::from(format!("{id}-md{i}")), m).selectable(true)).into_any_element(),
        Seg::Code { lang, lines } => code_block(p, format!("{id}-code{i}").into(), if live { "" } else { &lang }, &lines, id.starts_with("msg-"), cx).into_any_element(),
    }))
}

impl Huddle {
    fn act(&self, a: Act, cx: &mut Context<Self>) -> Box<dyn Fn(&ClickEvent, &mut Window, &mut App)> {
        Box::new(cx.listener(move |this, _: &ClickEvent, window, cx| this.run(a.clone(), window, cx)))
    }

    fn button(&self, p: &Pal, id: &str, label: &str, k: &str, primary: bool, enabled: bool, a: Act, cx: &mut Context<Self>) -> Stateful<Div> {
        let b = h_flex().id(SharedString::from(id.to_string())).h(px(34.)).px(px(14.)).gap(px(10.)).rounded(px(8.)).text_size(px(13.5))
            .font_weight(FontWeight::MEDIUM).flex_none()
            .child(label.to_string())
            .when(!k.is_empty(), |d| d.child(keys(p, k, primary)));
        let b = if primary && !enabled {
            b.border_1().border_color(p.border).text_color(p.fg.opacity(0.4))
        } else if primary {
            b.bg(p.accent).text_color(p.accent_fg).shadow(vec![BoxShadow { color: p.accent.opacity(0.28), offset: point(px(0.), px(2.)), blur_radius: px(6.), spread_radius: px(0.), inset: false }])
                .hover(|s| s.bg(p.accent.opacity(0.92)))
        } else {
            b.bg(p.surface).border_1().border_color(p.border).text_color(p.fg).hover(|s| s.border_color(p.border_strong))
        };
        if enabled { b.cursor_pointer().on_click(self.act(a, cx)) } else if primary { b } else { b.opacity(0.45) }
    }

    fn ghost(&self, p: &Pal, id: &str, ic: IconName, label: &str, a: Act, cx: &mut Context<Self>) -> Stateful<Div> {
        h_flex().id(SharedString::from(id.to_string())).gap(px(6.)).h(px(28.)).px(px(8.)).rounded(px(6.)).text_size(px(12.5))
            .text_color(p.muted).cursor_pointer().hover(|s| s.bg(p.accent_soft).text_color(p.fg))
            .child(icon(ic, 14., p.muted)).child(label.to_string()).on_click(self.act(a, cx))
    }

    // ---------- title bar ----------

    fn titlebar(&self, p: &Pal, cx: &mut Context<Self>) -> impl IntoElement {
        let s = self.cur();
        let unread = self.calls.iter().any(|s| s.unread.iter().any(|u| *u));
        let fuse = s.map(|s| (hour_frac(&s.call), if s.call.live() && s.call.remaining_secs() >= 600 { p.border_strong } else { ring_color(p, &s.call) }));
        h_flex().relative().h(px(48.)).flex_none().pl(px(84.)).pr(px(12.)).gap(px(12.)).border_b_1().border_color(p.border).bg(p.bg)
            // The selected call's time left, as a fuse burning along the divider.
            .when_some(fuse, |d, (f, col)| d.child(div().absolute().left_0().bottom(px(-1.)).h(px(2.)).w(relative(f)).bg(col.opacity(0.7))))
            .on_mouse_down(MouseButton::Left, |e, w, _| if e.click_count == 2 { w.titlebar_double_click() } else { w.start_window_move() })
            .child(match s {
                Some(s) => {
                    let c = &s.call;
                    let secs = c.remaining_secs();
                    let tc = time_color(p, secs, c.state);
                    h_flex().flex_1().min_w_0().gap(px(10.))
                        .child(div().text_size(px(13.5)).font_weight(FontWeight::SEMIBOLD).text_color(p.fg).truncate().child(crate::app::title(c)))
                        .child(div().text_size(px(12.5)).text_color(p.muted).truncate().child(
                            [c.repo(), c.request.branch.clone(), c.short_id()].into_iter().filter(|x| !x.is_empty() && !crate::app::title(c).contains(x.as_str())).collect::<Vec<_>>().join("  ·  ")))
                        .child(div().flex_1())
                        .when(self.left_w < 200., |d| d.child(h_flex().gap(px(6.)).flex_none().text_size(px(12.5)).text_color(tc)
                            .child(ring(hour_frac(c), ring_color(p, c), ring_track(p, c), 14.))
                            .child(match c.state { CallState::Cancelled => "agent left".into(), CallState::Expired => "expired".into(), _ => format!("{} left", mins(secs)) })))
                        .into_any_element()
                }
                None => h_flex().flex_1().child(div().text_size(px(13.5)).font_weight(FontWeight::SEMIBOLD).text_color(p.muted).child("Huddle")).into_any_element(),
            })
            .child(h_flex().id("open-palette").flex_none().gap(px(8.)).h(px(30.)).pl(px(10.)).pr(px(6.)).rounded(px(8.))
                .border_1().border_color(p.border).cursor_pointer().hover(|s| s.border_color(p.border_strong).bg(p.surface))
                .child(icon(IconName::Search, 14., p.muted))
                .child(div().text_size(px(12.5)).text_color(p.muted).child("Actions"))
                .child(keys(p, "⌘ K", false))
                .on_click(self.act(Act::Palette, cx)))
            .when(s.is_some(), |d| d.child(div().relative().child(
                div().id("toggle-chat").size(px(30.)).flex().items_center().justify_center().rounded(px(8.)).cursor_pointer()
                    .when(self.chat_open, |d| d.bg(p.accent_soft)).hover(|s| s.bg(p.accent_soft))
                    .child(icon(IconName::PanelRight, 16., if self.chat_open { p.accent } else { p.muted }))
                    .on_click(self.act(Act::ToggleChat, cx)))
                .when(unread && !self.chat_open, |d| d.child(div().absolute().top(px(4.)).right(px(4.)).size(px(7.)).rounded_full().bg(p.accent)))))
    }

    // ---------- inbox rail ----------

    fn rail(&self, p: &Pal, window: &Window, cx: &mut Context<Self>) -> AnyElement {
        if self.chat_open || window.viewport_size().width < px(1000.) { return self.rail_compact(p, cx).into_any_element(); }
        let waiting = self.calls.iter().filter(|s| s.call.live()).count();
        let ended = self.calls.len() - waiting;
        v_flex().w(px(256.)).flex_none().h_full().bg(p.rail).border_r_1().border_color(p.border)
            .child(h_flex().px(px(18.)).pt(px(14.)).pb(px(8.)).gap(px(8.)).text_size(px(12.)).text_color(p.muted)
                .child("Waiting on you").child(div().font_family(MONO_FONT).child(waiting.to_string())).child(div().flex_1())
                .when(ended > 0, |d| d.child(div().id("clear-ended").px(px(6.)).rounded(px(5.)).cursor_pointer().hover(|s| s.bg(p.surface).text_color(p.fg))
                    .child(format!("Clear {ended} ended")).on_click(self.act(Act::ClearEnded, cx)))))
            .child(div().id("rail-scroll").flex_1().min_h_0().overflow_y_scroll().child(v_flex().px(px(10.)).pb(px(10.)).gap(px(4.))
                .children(self.calls.iter().enumerate().map(|(i, s)| self.rail_card(p, i, s, cx)))))
            .into_any_element()
    }

    /// With the discussion open the rail shrinks to rings so options and preview keep their room.
    fn rail_compact(&self, p: &Pal, cx: &mut Context<Self>) -> impl IntoElement {
        v_flex().id("rail-mini").w(px(60.)).flex_none().h_full().overflow_y_scroll().bg(p.rail).border_r_1().border_color(p.border).py(px(12.)).gap(px(6.)).items_center()
            .children(self.calls.iter().enumerate().map(|(i, s)| {
                let c = &s.call;
                let sel = i == self.sel;
                let tip = format!("{} · {}", crate::app::title(c), mins(c.remaining_secs()));
                div().id(("mini", c.id)).tooltip(move |window, cx| gpui_component::tooltip::Tooltip::new(tip.clone()).build(window, cx)).relative().size(px(40.)).rounded(px(10.)).flex().items_center().justify_center().cursor_pointer()
                    .map(|d| if sel { d.bg(p.surface).border_1().border_color(p.border_strong) } else { d.hover(|s| s.bg(p.surface.opacity(0.6))) })
                    .child(ring(hour_frac(c), ring_color(p, c), ring_track(p, c), 26.))
                    .child(div().absolute().inset_0().flex().items_center().justify_center().text_size(px(11.)).font_weight(FontWeight::SEMIBOLD)
                        .text_color(if sel { p.fg } else { p.muted }).when(self.cmd_held, |d| d.child(s.num.to_string())))
                    .when(s.unread.iter().any(|u| *u), |d| d.child(div().absolute().top(px(3.)).right(px(3.)).size(px(7.)).rounded_full().bg(p.accent)))
                    .on_click(self.act(Act::Call(i), cx))
            }))
    }

    fn rail_card(&self, p: &Pal, i: usize, s: &Slot, cx: &mut Context<Self>) -> AnyElement {
        let c = &s.call;
        let sel = i == self.sel;
        let secs = c.remaining_secs();
        let tc = time_color(p, secs, c.state);
        let unread = s.unread.iter().any(|u| *u);
        let card = v_flex().id(("call", c.id)).gap(px(4.)).px(px(10.)).py(px(9.)).rounded(px(10.)).cursor_pointer()
            .map(|d| if sel { d.bg(p.surface).shadow(vec![BoxShadow { color: hsla(0., 0., 0., if p.dark { 0.35 } else { 0.07 }), offset: point(px(0.), px(1.)), blur_radius: px(3.), spread_radius: px(0.), inset: false }]) } else { d.hover(|s| s.bg(p.surface.opacity(0.6))) })
            .child(h_flex().gap(px(8.))
                .child(ring(hour_frac(c), ring_color(p, c), ring_track(p, c), 14.))
                .child(div().flex_1().min_w_0().text_size(px(13.)).font_weight(if s.seen || sel { FontWeight::MEDIUM } else { FontWeight::SEMIBOLD }).text_color(if c.live() { p.fg } else { p.muted }).truncate().child(crate::app::title(c)))
                .when(unread || (!s.seen && !sel), |d| d.child(div().size(px(7.)).rounded_full().bg(p.accent)))
                .when(s.num < 10 && self.cmd_held, |d| d.child(keys(p, &format!("⌘{}", s.num), false)))
                )
            .child(h_flex().pl(px(22.)).gap(px(6.)).text_size(px(12.)).text_color(p.muted)
                .child(div().truncate().child({
                    let twin = self.calls.iter().filter(|o| crate::app::title(&o.call) == crate::app::title(c)).count() > 1;
                    let base = if crate::app::title(c) == c.repo() { c.request.branch.clone() } else { c.repo() };
                    if twin { format!("{base} {}", c.short_id()) } else { base }
                }))
                .child("·")
                .child(div().flex_none().text_color(tc).child(match c.state { CallState::Cancelled => "agent left".into(), CallState::Expired => "expired".into(), _ => format!("{} left", mins(secs)) }))
                .child(div().flex_1())
                .child(div().flex_none().font_family(MONO_FONT).text_size(px(11.)).when(c.answered_count() == c.q.len(), |d| d.text_color(p.green)).child(format!("{}/{}", c.answered_count(), c.q.len()))))
            .on_click(self.act(Act::Call(i), cx));
        let age = s.born.elapsed();
        if age < Duration::from_millis(2200) {
            // A new call slides in with an accent wash that fades over two seconds.
            let glow = p.accent;
            card.with_animation(("arrive", c.id), Animation::new(Duration::from_millis(2200)).with_easing(ease()), move |d, t| {
                d.border_1().border_color(glow.opacity(0.8 * (1. - t))).bg(glow.opacity(0.14 * (1. - t))).opacity((t * 4.).min(1.)).ml(px(12. * (1. - (t * 3.).min(1.))))
            }).into_any_element()
        } else {
            card.border_1().border_color(transparent_black()).into_any_element()
        }
    }

    // ---------- idle ----------

    fn idle(&self, p: &Pal, window: &Window, cx: &mut Context<Self>) -> impl IntoElement {
        let acc = p.accent;
        // One radar sweep every 10 s, only while the window is in front: idle CPU stays near zero.
        let beat = huddle_core::call::now_secs() / 10;
        let pulse = window.is_window_active();
        v_flex().flex_1().h_full().items_center().justify_center().gap(px(16.)).p(px(32.)).pb(px(80.))
            .child(div().size(px(160.)).relative().flex().items_center().justify_center()
                .when(pulse, |d| d.child(div().absolute().size(px(84.)).rounded_full().border_1().border_color(acc.opacity(0.))
                    .with_animation(("radar", beat as u64), Animation::new(Duration::from_millis(2400)).with_easing(ease()),
                        move |d, t| { let r = 84. + 76. * t; d.size(px(r)).top(px(80. - r / 2.)).left(px(80. - r / 2.)).border_color(acc.opacity(0.45 * (1. - t))) })))
                .child(div().absolute().size(px(120.)).rounded_full().border_1().border_color(acc.opacity(if p.dark { 0.14 } else { 0.22 })))
                .child(div().absolute().size(px(84.)).rounded_full().border_1().border_color(acc.opacity(0.3)))
                .child(div().size(px(48.)).rounded_full().bg(p.accent_soft).border_1().border_color(acc.opacity(0.5)).flex().items_center().justify_center()
                    .child(icon(IconName::Inbox, 20., acc))))
            .child(div().text_size(px(22.)).font_weight(FontWeight::SEMIBOLD).text_color(p.fg).child(if self.history.is_empty() { "All quiet" } else { "All clear" }))
            .child(div().max_w(px(440.)).text_center().text_size(px(14.)).line_height(relative(1.5)).text_color(p.muted)
                .child(match self.answered_total {
                    0 => "Questions from your agents land here. They wait while you answer.".to_string(),
                    1 => "One call handled this session. New questions land here.".to_string(),
                    n => format!("{n} calls handled this session. New questions land here."),
                }))
            .child(h_flex().gap(px(7.)).font_family(MONO_FONT).text_size(px(11.)).text_color(p.faint)
                .child(div().size(px(6.)).rounded_full().bg(if self.live { p.green } else { p.accent }))
                .id("socket").tooltip({ let t = self.socket.clone(); move |w, cx| gpui_component::tooltip::Tooltip::new(t.clone()).build(w, cx) })
                .child(if self.live { "Listening for Claude Code" } else { "Listening · demo" }))
            .when(!self.history.is_empty(), |d| d.child(v_flex().w(px(380.)).mt(px(12.)).gap(px(2.))
                .child(div().px(px(4.)).pb(px(4.)).text_size(px(12.)).text_color(p.muted).child("Recently"))
                .children(self.history.iter().map(|h| h_flex().gap(px(10.)).px(px(4.)).py(px(6.)).border_t_1().border_color(p.border).text_size(px(13.))
                    .child(icon(match h.outcome { "Answered" => IconName::CircleCheck, "Sent back" => IconName::Undo2, _ => IconName::CircleX }, 14., if h.outcome == "Answered" { p.green } else { p.muted }))
                    .child(div().flex_1().truncate().text_color(p.fg).child(h.title.clone()))
                    .child(div().text_color(p.muted).child(h.repo.clone()))
                    .child(div().text_color(p.faint).text_size(px(12.)).child(ago(h.at.elapsed().as_secs())))))))
            .child(h_flex().mt(px(8.)).gap(px(6.)).text_size(px(12.)).text_color(p.faint).child(keys(p, "?", false)).child("keyboard")
                .id("idle-k").cursor_pointer().on_click(self.act(Act::Help, cx)))
    }

    // ---------- the call ----------

    fn call_view(&self, p: &Pal, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let s = self.cur().unwrap();
        let c = &s.call;
        let qi = s.qi;
        let q = &c.request.questions[qi];
        let cursor = s.cursor[qi];
        // Decided per call, not per question, so the layout does not jump while stepping through it.
        let has_preview = c.request.questions.iter().flat_map(|q| &q.options).any(|o| o.preview.as_deref().is_some_and(|x| !x.trim().is_empty()));
        let has = |o: usize| o < q.options.len() && q.options[o].preview.as_deref().is_some_and(|x| !x.trim().is_empty());
        let shown = self.hover_opt.filter(|&o| has(o))
            .or(Some(cursor).filter(|&o| has(o)))
            .or_else(|| c.q[qi].picked.iter().copied().find(|&o| has(o)));
        let suggested = c.threads[qi].iter().rev().find_map(|m| m.pick.clone()).filter(|pk| pk.q == qi).map(|pk| pk.options).unwrap_or_default();
        let vw = window.viewport_size().width;
        let rail_w = if self.calls.len() < 2 { 0. } else if self.chat_open || vw < px(1000.) { 60. } else { 256. };
        let center_w = vw - px(rail_w + if self.chat_open { chat_w(vw, self.chat_width) } else { 0. });
        let wide = center_w > px(860.);

        let options = v_flex().gap(px(8.)).w_full().when(self.send_back, |d| d.opacity(0.45))
            .children(q.options.iter().enumerate().map(|(oi, o)| self.option_card(p, s, oi, &o.label, o.description.as_deref(), suggested.contains(&oi), cx)))
            .child(self.other_card(p, s, cx));

        let q_has_preview = q.options.iter().any(|o| o.preview.as_deref().is_some_and(|x| !x.trim().is_empty()));
        let mut preview = (has_preview && (q_has_preview || shown.is_some())).then(|| {
            let body = match shown {
                Some(o) => {
                    let o_ = &q.options[o];
                    let acc = p.accent;
                    v_flex().gap(px(12.))
                        .child(h_flex().gap(px(8.)).text_size(px(12.)).text_color(p.muted)
                            .child(div().size(px(6.)).rounded_full().bg(acc)).child(div().truncate().child(format!("Preview · {}", clean_label(&o_.label)))))
                        .child(rich(p, format!("pv-{}-{}-{}", c.id, qi, o), o_.preview.as_deref().unwrap_or(""), 14., false, cx))
                        .with_animation(SharedString::from(format!("pvfade-{}-{}-{}", c.id, qi, o)), Animation::new(Duration::from_millis(180)).with_easing(ease()),
                            |d, t| d.opacity(t).mt(px(6. * (1. - t))))
                        .into_any_element()
                }
                None => div().text_size(px(13.)).text_color(p.faint).child(match q.options.get(cursor).filter(|_| q.options.iter().any(|o| o.preview.is_some())) {
                    Some(o) => format!("No preview for “{}”.", clean_label(&o.label)),
                    None if cursor < q.options.len() => "The agent sent no previews for this question.".to_string(),
                    None => "Your own answer has no preview.".to_string(),
                }).into_any_element(),
            };
            div().p(px(18.)).rounded(px(12.)).bg(p.raised).border_1().border_color(p.border).when(self.send_back, |d| d.opacity(0.45)).child(body)
        });

        let header = v_flex().gap(px(8.)).max_w(px(780.))
            .child(div().text_size(px(22.)).line_height(relative(1.35)).font_weight(FontWeight::MEDIUM).text_color(p.fg).child(inline_code(&q.question, p)))
            .child(h_flex().gap(px(8.)).text_size(px(12.5)).text_color(p.muted)
                .when(c.q.len() == 1 && !c.request.title.is_empty(), |d| d.child(c.header(qi)).child("·"))
                .child(if c.multi(qi) { "Choose any that apply" } else { "Choose one" })
                );

        let lower = v_flex().gap(px(10.)).w_full()
            .child(if self.send_back { self.send_back_panel(p, s, cx).into_any_element() } else { self.note_panel(p, s, cx).into_any_element() });

        let body = if wide && has_preview {
            let pv = preview.take();
            h_flex().items_start().gap(px(24.)).w_full().flex_shrink(1.).min_h_0()
                .child(div().id("opts-scroll").w(relative(0.46)).flex_none().max_h_full().overflow_y_scroll().child(v_flex().gap(px(16.)).pb(px(24.)).child(options).child(lower)))
                .child(div().id("preview-scroll").flex_1().min_w_0().max_h_full().overflow_y_scroll().children(pv.map(|pv| pv.mb(px(24.)))))
                .into_any_element()
        } else {
            div().id("one-col").flex_shrink(1.).min_h_0().overflow_y_scroll().child(
                v_flex().gap(px(16.)).pb(px(24.)).max_w(px(if has_preview { 780. } else { 600. })).child(options).child(lower)
                    .children(preview.map(|pv| div().id("preview-stacked").max_h(px(300.)).overflow_y_scroll().child(pv))))
                .into_any_element()
        };

        let top = if c.q.len() > 1 { 18. } else { 28. };
        let fade = p.bg;
        v_flex().flex_1().min_w_0().h_full().relative()
            .when(!c.live(), |d| d.child(self.ended_banner(p, s, cx)))
            .when(c.q.len() > 1, |d| d.child(self.stepper(p, s, cx)))
            .child(v_flex().flex_1().min_h_0().px(px(32.)).gap(px(20.)).w_full().max_w(px(1480.)).mx_auto()
                .child(header)
                .child(body)
                // Changing call or question: the content settles in from a few pixels away.
                .with_animation(SharedString::from(format!("enter-{}-{}", c.id, qi)), Animation::new(Duration::from_millis(220)).with_easing(ease()),
                    move |d, t| d.opacity(0.35 + 0.65 * t).pt(px(top + 10. * (1. - t)))))
            .child(div().absolute().left_0().right_0().bottom(px(64.)).h(px(24.))
                .bg(linear_gradient(180., linear_color_stop(fade.opacity(0.), 0.), linear_color_stop(fade, 1.))))
            .child(self.bottom_bar(p, s, cx))
    }

    fn ended_banner(&self, p: &Pal, s: &Slot, cx: &mut Context<Self>) -> impl IntoElement {
        let (t, col, soft) = match s.call.state {
            CallState::Expired => ("This call timed out. The agent moved on without your answer.", p.amber, p.amber_soft),
            _ => ("The agent stopped waiting. Answers to this call can no longer be sent.", p.red, p.red_soft),
        };
        h_flex().px(px(32.)).py(px(10.)).gap(px(10.)).bg(soft).border_b_1().border_color(p.border).text_size(px(13.)).text_color(p.fg)
            .child(icon(IconName::TriangleAlert, 15., col)).child(div().flex_1().child(t))
            .child(self.button(p, "dismiss", "Dismiss", "", false, true, Act::Dismiss, cx))
    }

    fn stepper(&self, p: &Pal, s: &Slot, cx: &mut Context<Self>) -> impl IntoElement {
        let c = &s.call;
        h_flex().w_full().max_w(px(1480.)).mx_auto().px(px(28.)).pt(px(14.)).gap(px(6.)).flex_wrap().children((0..c.q.len()).map(|i| {
            let on = i == s.qi;
            let done = c.answered(i);
            let flagged = self.send_back && c.q[i].flagged;
            h_flex().id(("step", i)).gap(px(7.)).h(px(30.)).px(px(10.)).rounded(px(8.)).cursor_pointer().text_size(px(13.))
                .map(|d| if on { d.bg(p.surface).border_1().border_color(p.border_strong).text_color(p.fg) } else { d.border_1().border_color(transparent_black()).text_color(p.muted).hover(|s| s.bg(p.surface.opacity(0.7))) })
                .child(div().size(px(18.)).rounded_full().flex().items_center().justify_center().text_size(px(11.)).font_family(MONO_FONT)
                    .map(|d| if flagged { d.bg(p.amber_soft).child(icon(IconName::Undo2, 11., p.amber)) }
                        else if done { d.bg(p.green_soft).child(icon(IconName::Check, 11., p.green)) }
                        else { d.border_1().border_color(p.border_strong).text_color(p.muted).child((i + 1).to_string()) }))
                .child(c.header(i))
                .when(s.unread[i], |d| d.child(div().size(px(6.)).rounded_full().bg(p.accent)))
                .when(!s.unread[i] && !c.threads[i].is_empty(), |d| d.child(div().id(("discussed", i)).tooltip(|w, cx| gpui_component::tooltip::Tooltip::new("Discussed with the assistant").build(w, cx)).child(icon(IconName::Bot, 12., p.faint))))
                .on_click(self.act(Act::Question(i), cx))
                .map(|d| match self.nudge {
                    Some((id, q, at)) if id == c.id && q == i && !on && at.elapsed() < Duration::from_millis(1000) => {
                        let acc = p.accent;
                        d.with_animation(SharedString::from(format!("nudge-{at:?}")), Animation::new(Duration::from_millis(900)),
                            move |d, t| d.border_color(acc.opacity(0.8 * (0.5 - 0.5 * (t * 4. * std::f32::consts::PI).cos())))).into_any_element()
                    }
                    _ => d.into_any_element(),
                })
        })).child(div().flex_1()).child(h_flex().gap(px(6.)).text_size(px(11.5)).text_color(p.faint).child(keys(p, "←", false)).child(keys(p, "→", false)))
    }

    fn option_card(&self, p: &Pal, s: &Slot, oi: usize, label: &str, desc: Option<&str>, suggested: bool, cx: &mut Context<Self>) -> AnyElement {
        let c = &s.call;
        let qi = s.qi;
        let picked = c.q[qi].picked.contains(&oi);
        let focused = s.cursor[qi] == oi;
        let multi = c.multi(qi);
        let acc = p.accent;
        let ind = div().size(px(18.)).flex_none().mt(px(1.)).flex().items_center().justify_center()
            .map(|d| if multi { d.rounded(px(5.)) } else { d.rounded_full() })
            .map(|d| if picked { d.bg(acc) } else { d.border_1().border_color(p.border_strong).bg(p.surface) })
            .when(picked, |d| d.child(if multi {
                icon(IconName::Check, 12., p.accent_fg).into_any_element()
            } else {
                div().size(px(7.)).rounded_full().bg(p.accent_fg).into_any_element()
            }));
        let ind = if picked {
            ind.with_animation(SharedString::from(format!("pick-{}-{qi}-{oi}-{}", c.id, c.q[qi].picked.len())), Animation::new(Duration::from_millis(220)).with_easing(ease()),
                |d, t| d.opacity(0.4 + 0.6 * t)).into_any_element()
        } else { ind.into_any_element() };
        let lit = self.apply_hover.as_ref().is_some_and(|(q, os)| *q == qi && os.contains(&oi));
        let card = h_flex().id(SharedString::from(format!("opt-{}-{qi}-{oi}", c.id))).items_start().gap(px(12.)).px(px(14.)).py(px(12.)).rounded(px(10.)).cursor_pointer()
            .border_1()
            .map(|d| if picked { d.bg(p.surface.blend(p.accent_soft)).border_color(p.accent_line) } else { d.bg(p.surface).border_color(p.border).hover(|s| s.border_color(p.border_strong)) })
            .map(|d| if focused && c.live() && !self.send_back {
                if self.kb_active { d.border_2().border_color(if picked { acc } else { p.fg.opacity(0.4) }).m(px(-1.)) } else if picked { d } else { d.border_color(p.border_strong) }
            } else { d })
            .when(lit, |d| d.border_color(acc).shadow(vec![BoxShadow { color: acc.opacity(0.35), offset: point(px(0.), px(0.)), blur_radius: px(14.), spread_radius: px(0.), inset: false }]))
            .child(ind)
            .child(v_flex().flex_1().min_w_0().gap(px(3.))
                .child(h_flex().gap(px(8.)).items_start().child(div().flex_1().min_w_0().text_size(px(14.5)).font_weight(FontWeight::MEDIUM).text_color(p.fg).child(clean_label(label)))
                    .map(|d| {
                        let agent = label.contains("(Recommended)");
                        let (t, tint) = match (agent, suggested) { (true, true) => ("Both pick this", true), (false, true) => ("Assistant's pick", true), (true, false) => ("Agent's pick", false), _ => ("", false) };
                        d.when(!t.is_empty(), |d| d.child(h_flex().flex_none().gap(px(4.)).px(px(7.)).h(px(20.)).rounded(px(6.)).text_size(px(11.5))
                            .map(|c| if tint { c.bg(p.accent_soft).text_color(acc).child(icon(IconName::Star, 10., acc)) } else { c.border_1().border_color(p.border_strong).text_color(p.muted).child(icon(IconName::Star, 10., p.muted)) })
                            .child(t)))
                    }))
                .when_some(desc.filter(|d| !d.is_empty()), |d, t| d.child(div().text_size(px(13.)).line_height(relative(1.45)).text_color(p.muted).child(t.to_string()))))
            .child({
                // The keycap dips when its option is picked, like a key going down.
                let k = keys(p, DIGITS[oi.min(8)], false).opacity(if oi < 9 { 1. } else { 0. });
                if picked {
                    k.with_animation(SharedString::from(format!("cap-{}-{qi}-{oi}-{}", c.id, c.q[qi].picked.len())), Animation::new(Duration::from_millis(160)),
                        |d, t| d.mt(px(2. * (1. - t)))).into_any_element()
                } else { k.into_any_element() }
            })
            .on_click(self.act(Act::Pick(oi), cx))
            .on_hover(cx.listener(move |this, h: &bool, _, cx| {
                let was = this.hover_opt;
                if *h { this.hover_opt = Some(oi); } else if this.hover_opt == Some(oi) { this.hover_opt = None; }
                if was != this.hover_opt { cx.notify(); }
            }));
        if suggested && !picked {
            card.with_animation(SharedString::from(format!("sugg-{}-{qi}-{oi}", c.id)), Animation::new(Duration::from_millis(4200)),
                move |d, t| d.border_color(acc.opacity(0.3 + 0.45 * (0.5 - 0.5 * (t * 6. * std::f32::consts::PI).cos())))).into_any_element()
        } else { card.into_any_element() }
    }

    fn other_card(&self, p: &Pal, s: &Slot, cx: &mut Context<Self>) -> impl IntoElement {
        let c = &s.call;
        let qi = s.qi;
        let oi = c.other_index(qi);
        let picked = c.q[qi].picked.contains(&oi);
        let focused = s.cursor[qi] == oi;
        let acc = p.accent;
        v_flex().id(SharedString::from(format!("other-{}-{qi}", c.id))).gap(px(8.)).px(px(14.)).py(px(11.)).rounded(px(10.)).cursor_pointer().border_1()
            .map(|d| if picked { d.bg(p.surface.blend(p.accent_soft)).border_color(p.accent_line) } else { d.border_dashed().border_color(p.border_strong).hover(|s| s.bg(p.surface)) })
            .map(|d| if focused && c.live() && !self.send_back {
                if self.kb_active { d.border_2().border_color(if picked { acc } else { p.fg.opacity(0.4) }).m(px(-1.)) } else if picked { d } else { d.border_color(p.border_strong) }
            } else { d })
            .child(h_flex().gap(px(12.))
                .child(icon(IconName::Ellipsis, 16., if picked { acc } else { p.muted }))
                .child(div().flex_1().text_size(px(14.)).text_color(if picked { p.fg } else { p.muted }).child("Something else"))
                .child(keys(p, "O", false)))
            .when(picked, |d| d.child(div().pl(px(28.)).child(Input::new(&s.ui[qi].other).small())))
            .on_click(self.act(Act::Other, cx))
    }

    fn note_panel(&self, p: &Pal, s: &Slot, cx: &mut Context<Self>) -> impl IntoElement {
        let c = &s.call;
        let qi = s.qi;
        let st = &c.q[qi];
        let open = s.ui[qi].note_open || !st.note.is_empty() || st.drafting;
        if !open {
            return h_flex().ml(px(-8.)).gap(px(4.)).child(self.ghost(p, "add-note", IconName::Plus, "Add a note for the agent", Act::Note, cx)).child(keys(p, "N", false)).into_any_element();
        }
        v_flex().gap(px(8.))
            .child(h_flex().gap(px(8.)).text_size(px(12.5)).text_color(p.muted)
                .child(icon(IconName::FileText, 13., p.muted)).child("Note for the agent")
                .when(st.drafted, |d| d.child(h_flex().flex_none().gap(px(4.)).text_color(p.accent).child(icon(IconName::Bot, 12., p.accent)).child("drafted")))
                .child(div().flex_1())
                .when(st.drafting, |d| d.child(h_flex().gap(px(6.)).child(Spinner::new().with_size(px(12.))).child("Drafting…")))
                .when(st.note_backup.is_some(), |d| d.child(self.ghost(p, "undo-draft", IconName::Undo, "Undo", Act::UndoDraft, cx)))
                .when(c.can_draft(qi), |d| d.child(self.ghost(p, "draft-note", IconName::Bot, "Draft from discussion", Act::DraftNote, cx))))
            .child(Textarea::new(&s.ui[qi].note))
            .into_any_element()
    }

    fn send_back_panel(&self, p: &Pal, s: &Slot, cx: &mut Context<Self>) -> impl IntoElement {
        let c = &s.call;
        let qi = s.qi;
        let st = &c.q[qi];
        v_flex().gap(px(10.)).p(px(14.)).rounded(px(10.)).bg(p.amber_soft).border_1().border_color(p.amber.opacity(0.35))
            .child(h_flex().gap(px(10.)).text_size(px(13.)).text_color(p.fg)
                .when(c.q.len() == 1, |d| d.child(icon(IconName::Undo2, 15., p.amber)))
                .when(c.q.len() > 1, |d| d.child(div().id("flag").size(px(18.)).rounded(px(5.)).cursor_pointer().flex().items_center().justify_center()
                    .map(|d| if st.flagged { d.bg(p.amber).child(icon(IconName::Check, 12., p.surface)) } else { d.border_1().border_color(p.border_strong).bg(p.surface) })
                    .on_click(self.act(Act::Flag(qi), cx))))
                .child(div().flex_1().font_weight(FontWeight::MEDIUM).child("Ask this question differently"))
                .when(st.drafting, |d| d.child(Spinner::new().with_size(px(12.))))
                .when(c.can_draft(qi), |d| d.child(self.ghost(p, "draft-reason", IconName::Bot, "Draft from discussion", Act::DraftReason, cx))))
            .child(Textarea::new(&s.ui[qi].reason))
            .child(div().text_size(px(12.)).text_color(p.muted).child({
                let kept = (0..c.q.len()).filter(|&i| !c.q[i].flagged && c.answered(i)).count();
                match kept { 0 => "The agent asks again; nothing else is sent.".to_string(), 1 => "Your 1 other answer goes along so the agent keeps it.".to_string(), n => format!("Your {n} other answers go along so the agent keeps them.") }
            }))
    }

    fn bottom_bar(&self, p: &Pal, s: &Slot, cx: &mut Context<Self>) -> impl IntoElement {
        let c = &s.call;
        let n = c.q.len();
        let done = c.answered_count();
        let live = c.live();
        let pending_back = !self.send_back && c.send_back_response().is_some();
        let left = if pending_back {
            let k = c.q.iter().filter(|q| q.flagged && !q.reason.trim().is_empty()).count();
            h_flex().gap(px(8.)).text_size(px(13.)).text_color(p.amber).child(icon(IconName::Undo2, 14., p.amber))
                .child(div().min_w_0().truncate().child(format!("{k} question{} will be sent back with your reason", if k == 1 { "" } else { "s" }))).into_any_element()
        } else if self.send_back {
            let k = c.q.iter().filter(|q| q.flagged && !q.reason.trim().is_empty()).count();
            div().text_size(px(13.)).text_color(p.muted).when(n > 1 && k > 0, |d| d.child(format!("{k} of {n} to send back"))).into_any_element()
        } else {
            h_flex().gap(px(10.)).text_size(px(13.)).text_color(p.muted)
                .map(|d| if done == 0 {
                    d.child(div().min_w_0().truncate().child("Nothing answered yet"))
                } else if done == n {
                    d.child(h_flex().gap(px(6.)).text_color(p.green).child(icon(IconName::CircleCheck, 14., p.green)).child("Ready to send"))
                } else {
                    d.child(div().flex_none().child(format!("{done} of {n} answered"))).child(div().min_w_0().truncate().text_color(p.faint).child(format!("·  {} left", n - done)))
                })
                .into_any_element()
        };
        let text_btn = |id: &str, label: String, k: &'static str, a: Act, cx: &mut Context<Self>| h_flex().id(SharedString::from(id.to_string())).gap(px(6.)).h(px(34.)).px(px(10.)).rounded(px(8.))
            .text_size(px(13.)).text_color(p.muted).cursor_pointer().hover(|s| s.bg(p.accent_soft).text_color(p.fg))
            .child(label).when(!k.is_empty(), |d| d.child(keys(p, k, false))).on_click(self.act(a, cx));
        h_flex().h(px(64.)).flex_none().px(px(32.)).gap(px(10.)).border_t_1().border_color(p.border).bg(p.bg)
            .child(div().flex_1().min_w_0().overflow_hidden().child(left))
            .map(|d| if self.send_back {
                d.child(self.button(p, "cancel-sb", "Cancel", "esc", false, true, Act::SendBackMode, cx))
                    .child(self.button(p, "send-back", "Send back", "⌘ ⇧ ↵", true, live && c.send_back_response().is_some(), Act::SendBack, cx))
            } else {
                // One fixed primary slot on the right: what to press next is always in the same place.
                let ap = crate::app::agent_picks_left(c);
                let acc = p.accent;
                let primary = if pending_back {
                    self.button(p, "submit", "Send back", "⌘ ↵", true, live, Act::Submit, cx).into_any_element()
                } else {
                    let label = if done < n && done > 0 { format!("Submit {done} of {n}") } else { "Submit".to_string() };
                    let b = self.button(p, "submit", &label, "⌘ ↵", done == n, live && done > 0, Act::Submit, cx);
                    if done > 0 && done < n { b.bg(p.accent_soft).text_color(p.accent).border_color(p.accent_line).into_any_element() }
                    else if done == n && live {
                        b.with_animation(SharedString::from(format!("ready-{}", c.id)), Animation::new(Duration::from_millis(700)).with_easing(ease()),
                            move |d, t| d.shadow(vec![BoxShadow { color: acc.opacity(0.45 * (1. - t)), offset: point(px(0.), px(0.)), blur_radius: px(4.), spread_radius: px(10. * t), inset: false }])).into_any_element()
                    } else { b.into_any_element() }
                };
                d.when(live && done == 0, |d| d.child(text_btn("skip", if n == 1 { "Skip".into() } else { "Skip all".into() }, "", Act::SkipAll, cx)))
                    // Accepting the asking agent's own picks stays a quiet shortcut, never the primary action.
                    .when(live && ap > 0, |d| d.child(text_btn("agent-picks", format!("Agent's pick{}", if ap == 1 { "" } else { "s" }), "⇧ A", Act::AgentPicks, cx)))
                    .child(self.button(p, "sb-mode", if pending_back { "Edit reason…" } else { "Send back…" }, "", false, live, Act::SendBackMode, cx))
                    .child(primary)
            })
    }

    // ---------- discussion ----------

    fn chat_panel(&self, p: &Pal, window: &Window, cx: &mut Context<Self>) -> impl IntoElement {
        let s = self.cur().unwrap();
        let c = &s.call;
        let qi = s.qi;
        let th = &c.threads[qi];
        let busy = th.last().is_some_and(|m| m.live);
        let composing = s.ui[qi].chat.focus_handle(cx).is_focused(window);
        let acc = p.accent;
        let dragging = self.drag_chat;
        v_flex().relative().w(px(chat_w(window.viewport_size().width, self.chat_width))).flex_none().h_full().bg(p.raised).border_l_1().border_color(p.border)
            .child(div().id("chat-divider").absolute().top_0().bottom_0().left(px(-4.)).w(px(8.)).cursor_col_resize()
                .child(div().mx_auto().w(px(2.)).h_full().when(dragging, |d| d.bg(acc.opacity(0.6))))
                .hover(|s| s.bg(acc.opacity(0.12)))
                .on_mouse_down(MouseButton::Left, cx.listener(|this, e: &MouseDownEvent, _, cx| {
                    if e.click_count == 2 { this.chat_width = None; this.save_ui(cx); } else { this.drag_chat = true; }
                    cx.stop_propagation();
                    cx.notify();
                })))
            .child(h_flex().h(px(46.)).flex_none().px(px(16.)).gap(px(8.)).border_b_1().border_color(p.border)
                .child(div().text_size(px(13.)).font_weight(FontWeight::SEMIBOLD).text_color(p.fg).child("Discussion"))
                .child(div().text_size(px(12.5)).text_color(p.muted).truncate().child(format!("Q{} · {}", qi + 1, c.header(qi))))
                .child(div().flex_1())
                .when(!th.is_empty(), |d| d.child(div().id("copy-thread").size(px(26.)).flex().items_center().justify_center().rounded(px(6.)).cursor_pointer()
                    .hover(|s| s.bg(p.accent_soft)).child(icon(IconName::Copy, 13., p.muted)).on_click(self.act(Act::CopyThread, cx))))
                .child(h_flex().id("model").tooltip({ let t = format!("{} · {} effort — click to change", label_of(&self.prefs.model), self.prefs.effort); move |w, cx| gpui_component::tooltip::Tooltip::new(t.clone()).build(w, cx) }).flex_none().gap(px(6.)).h(px(26.)).px(px(8.)).rounded(px(6.)).border_1().border_color(p.border).cursor_pointer()
                    .text_size(px(12.)).text_color(p.muted).hover(|s| s.border_color(p.border_strong))
                    .child(icon(IconName::Cpu, 12., p.muted)).child(label_of(&self.prefs.model))
                    .on_click(cx.listener(|this, _: &ClickEvent, window, cx| this.open_palette("model", window, cx)))))
            .child(div().id("thread").flex_1().min_h_0().overflow_y_scroll().track_scroll(&s.chat_scroll).child(
                v_flex().p(px(16.)).gap(px(14.))
                    .when(th.is_empty(), |d| d.child(self.chat_empty(p, cx)))
                    .children(th.iter().enumerate().map(|(i, m)| self.message(p, c.id, qi, i, m, cx)))
                    // Quick replies and Stop live at the end of the thread, so the composer row lines up with the main footer.
                    .when(busy, |d| d.child(h_flex().child(self.ghost(p, "stop", IconName::Pause, "Stop the reply  ⌘.", Act::StopChat, cx))))
                    .when(c.live() && !th.is_empty() && !busy, |d| d.child(h_flex().gap(px(6.)).flex_wrap().children(
                        [("Explain options", "Explain each option in plain words."), ("Your pick?", "Which option would you pick, and why?"), ("Draft a note", "/note")]
                            .into_iter().enumerate().map(|(i, (label, text))| h_flex().id(("chip", i)).h(px(26.)).px(px(10.)).rounded_full().border_1().border_color(p.border)
                                .bg(p.surface).text_size(px(12.)).text_color(p.muted).cursor_pointer().hover(|s| s.border_color(p.accent_line).text_color(p.fg))
                                .child(label).on_click(self.act(Act::Ask(text.into()), cx))))))))
            .child(h_flex().h(px(64.)).flex_none().px(px(16.)).border_t_1().border_color(p.border).bg(p.bg)
                .child(div().flex_1().child(Input::new(&s.ui[qi].chat).disabled(!c.live())))
                .when(composing, |d| d.child(div().pl(px(8.)).child(keys(p, "↵", false)))))
    }

    fn chat_empty(&self, p: &Pal, cx: &mut Context<Self>) -> impl IntoElement {
        v_flex().gap(px(10.)).pt(px(8.))
            .child(div().text_size(px(13.5)).line_height(relative(1.5)).text_color(p.muted)
                .child("A side assistant that has read the agent's conversation. It explains, compares and recommends; it never answers for you."))
            .children(["Which option would you pick, and why?", "What are the risks of each option?", "What does the agent already know about this?"].into_iter().enumerate().map(|(i, t)| {
                h_flex().id(("starter", i)).gap(px(8.)).px(px(10.)).py(px(8.)).rounded(px(8.)).border_1().border_color(p.border).bg(p.surface)
                    .text_size(px(13.)).text_color(p.fg).cursor_pointer().hover(|s| s.border_color(p.accent_line))
                    .child(icon(IconName::ArrowRight, 13., p.accent)).child(div().flex_1().min_w_0().truncate().child(t))
                    .on_click(self.act(Act::Ask(t.into()), cx))
            }))
    }

    fn message(&self, p: &Pal, cid: u64, qi: usize, i: usize, m: &ChatMsg, cx: &mut Context<Self>) -> AnyElement {
        if m.mine {
            return h_flex().justify_end().child(div().max_w(px(300.)).px(px(12.)).py(px(8.)).rounded(px(12.)).bg(p.accent_soft)
                .text_size(px(13.5)).line_height(relative(1.45)).text_color(p.fg).child(m.text.clone())).into_any_element();
        }
        let acc = p.accent;
        v_flex().gap(px(8.)).text_color(p.fg)
            .when_some(m.tool.clone(), |d, t| d.child(h_flex().gap(px(8.)).text_size(px(12.5)).text_color(p.muted)
                .child(Spinner::new().with_size(px(12.))).child(format!("{t}…"))))
            .when(m.live && m.text.is_empty() && m.tool.is_none(), |d| d.child(h_flex().gap(px(8.)).text_size(px(12.5)).text_color(p.muted)
                .child(Spinner::new().with_size(px(12.))).child("Thinking…")))
            .when(!m.shown().is_empty() && !m.failed, |d| d.child(rich(p, format!("msg-{cid}-{qi}-{i}"), &chat_text(m.shown(), m.live), 13.5, m.live, cx)))
            .when(m.live && !m.text.is_empty(), |d| d.child(div().w(px(7.)).h(px(15.)).rounded(px(2.)).bg(acc)
.opacity(0.7)))
            .when(m.failed, |d| d.child(v_flex().gap(px(8.)).px(px(12.)).py(px(10.)).rounded(px(8.)).bg(p.red_soft).text_size(px(13.)).text_color(p.fg)
                .child(h_flex().items_start().gap(px(8.)).child(div().mt(px(2.)).child(icon(IconName::CircleX, 14., p.red)))
                    .child(div().flex_1().min_w_0().line_height(relative(1.45)).child(m.text.clone())))
                .child(h_flex().ml(px(14.)).gap(px(4.)).child(self.ghost(p, "retry", IconName::RefreshCw, "Try again", Act::Retry, cx))
                    .when(m.text.contains("model"), |d| d.child(h_flex().id("change-model").gap(px(6.)).h(px(28.)).px(px(8.)).rounded(px(6.)).text_size(px(12.5))
                        .text_color(p.muted).cursor_pointer().hover(|s| s.bg(p.accent_soft).text_color(p.fg))
                        .child(icon(IconName::Cpu, 14., p.muted)).child("Change model")
                        .on_click(cx.listener(|this, _: &ClickEvent, window, cx| this.open_palette("model", window, cx))))))))
            .when_some(m.pick.clone(), |d, pk| {
                let labels = self.cur().map(|s| pk.options.iter().filter_map(|&o| s.call.request.questions[pk.q].options.get(o).map(|x| x.label.clone())).collect::<Vec<_>>().join(", ")).unwrap_or_default();
                let letters = pk.options.iter().map(|&o| ((b'a' + o as u8) as char).to_string()).collect::<Vec<_>>().join(",");
                let target = (pk.q, pk.options.clone());
                let _ = letters;
                let applied = self.cur().is_some_and(|s| pk.options.iter().all(|o| s.call.q[pk.q].picked.contains(o)));
                if applied {
                    return d.child(h_flex().gap(px(6.)).text_size(px(12.5)).text_color(p.green).child(icon(IconName::CircleCheck, 13., p.green)).child(format!("Applied {}", clean_label(&labels))));
                }
                d.child(h_flex().child(h_flex().id(("apply", i)).max_w(px(340.)).gap(px(8.)).px(px(10.)).h(px(32.)).rounded(px(8.)).bg(p.accent_soft)
                    .border_1().border_color(acc.opacity(0.3)).text_color(acc).text_size(px(13.)).font_weight(FontWeight::MEDIUM).cursor_pointer()
                    .hover(|s| s.border_color(acc))
                    .child(icon(IconName::CircleCheck, 13., acc))
                    .child(div().min_w_0().truncate().child(format!("Apply {}", clean_label(&labels))))
                    .child(keys(p, "A", false))
                    .on_hover(cx.listener(move |this, h: &bool, _, cx| { this.apply_hover = h.then(|| target.clone()); cx.notify(); }))
                    .on_click(self.act(Act::ApplyPick, cx))))
            })
            .into_any_element()
    }

    // ---------- palette ----------

    fn palette_view(&self, p: &Pal, cx: &mut Context<Self>) -> impl IntoElement {
        let ps = self.palette.as_ref().unwrap();
        let matches = self.palette_matches(cx);
        let sel = ps.sel.min(matches.len().saturating_sub(1));
        let acc = p.accent;
        let total = matches.len();
        let mut last_group = "";
        let mut rows: Vec<AnyElement> = vec![];
        let mut sel_child = 0;
        for (i, (cmd, hits)) in matches.into_iter().enumerate() {
            if cmd.group != last_group {
                last_group = cmd.group;
                rows.push(div().px(px(10.)).pt(px(if rows.is_empty() { 4. } else { 12. })).pb(px(4.)).text_size(px(11.5)).font_weight(FontWeight::MEDIUM)
                    .text_color(p.faint).child(cmd.group).into_any_element());
            }
            let on = i == sel;
            if on { sel_child = rows.len(); }
            let label = StyledText::new(cmd.label.clone()).with_highlights(hits.into_iter().map(|r| (r, HighlightStyle { color: Some(acc), font_weight: Some(FontWeight::SEMIBOLD), ..Default::default() })));
            let act = cmd.act.clone();
            let tick = cmd.on && !matches!(cmd.act, Act::Pick(_));
            let radio = matches!(cmd.act, Act::Pick(_));
            rows.push(h_flex().id(("cmd", i)).h(px(36.)).flex_none().px(px(10.)).gap(px(10.)).rounded(px(7.)).cursor_pointer()
                .when(on, |d| d.bg(p.accent_soft))
                .on_mouse_move(cx.listener(move |this, _: &MouseMoveEvent, _, cx| if let Some(ps) = &mut this.palette { if ps.sel != i { ps.sel = i; cx.notify(); } }))
                .map(|d| if radio {
                    d.child(div().size(px(14.)).flex_none().rounded_full().flex().items_center().justify_center()
                        .map(|r| if cmd.on { r.bg(acc).child(div().size(px(5.)).rounded_full().bg(p.accent_fg)) } else { r.border_1().border_color(p.border_strong) }))
                } else {
                    d.child(icon(cmd.icon.clone(), 14., if on || cmd.on { acc } else { p.muted }))
                })
                .child(div().flex_none().max_w(px(380.)).truncate().text_size(px(13.5)).text_color(p.fg).child(label))
                .child(div().flex_1().min_w_0().truncate().text_size(px(12.)).text_color(p.faint).child(cmd.detail.clone()))
                .when(tick, |d| d.child(icon(IconName::Check, 13., acc)))
                .when(!cmd.keys.is_empty(), |d| d.child(keys(p, cmd.keys, false)))
                .on_click(cx.listener(move |this, _: &ClickEvent, window, cx| { this.palette = None; this.focus_root(window, cx); this.run(act.clone(), window, cx); }))
                .into_any_element());
        }
        ps.scroll.scroll_to_item(sel_child);
        let empty = rows.is_empty();
        div().absolute().inset_0().flex().items_start().justify_center().pt(px(72.)).bg(p.scrim).occlude()
            .id("scrim").on_click(self.act(Act::Escape, cx))
            .child(v_flex().id("palette").w(px(640.)).max_h(px(480.)).rounded(px(14.)).bg(p.surface).border_1().border_color(p.border_strong).overflow_hidden()
                .shadow(vec![BoxShadow { color: hsla(0., 0., 0., if p.dark { 0.5 } else { 0.16 }), offset: point(px(0.), px(18.)), blur_radius: px(48.), spread_radius: px(-8.), inset: false }])
                .on_click(|_, _, cx| cx.stop_propagation())
                .child(h_flex().h(px(52.)).flex_none().px(px(16.)).gap(px(10.)).border_b_1().border_color(p.border)
                    .child(icon(IconName::Search, 16., p.muted))
                    .child(div().flex_1().text_size(px(15.)).child(Input::new(&ps.input).appearance(false))))
                .child(div().relative().child(div().id("cmd-list").max_h(px(372.)).overflow_y_scroll().track_scroll(&ps.scroll).p(px(6.)).pb(px(14.))
                    .children(rows)
                    .when(empty, |d| d.child(div().p(px(18.)).text_size(px(13.)).text_color(p.muted).child("Nothing matches. Try “submit”, “note” or an option name."))))
                    .child(div().absolute().bottom_0().left_0().right_0().h(px(22.))
                        .bg(linear_gradient(180., linear_color_stop(p.surface.opacity(0.), 0.), linear_color_stop(p.surface, 1.)))))
                .child(h_flex().h(px(36.)).flex_none().px(px(14.)).gap(px(6.)).border_t_1().border_color(p.border).bg(p.raised).text_size(px(11.5)).text_color(p.faint)
                    .child(keys(p, "↑ ↓", false)).child("move").child(div().w(px(8.)))
                    .child(keys(p, "↵", false)).child("run").child(div().w(px(8.)))
                    .child(keys(p, "esc", false)).child("close")
                    .child(div().flex_1()).child(format!("{total} action{}", if total == 1 { "" } else { "s" })))
                .with_animation(SharedString::from(format!("pal-{:?}", ps.born)), Animation::new(Duration::from_millis(160)).with_easing(ease()),
                    |d, t| d.opacity(t).mt(px(-8. * (1. - t)))))
    }

    fn pending_view(&self, p: &Pal, cx: &mut Context<Self>) -> Option<impl IntoElement> {
        let pd = self.pending.as_ref()?;
        let what = if pd.send_back { "Sending back" } else if pd.slot.call.answered_count() == 0 { "Skipping" } else { "Sending answers" };
        let (fg, bg, acc) = (p.bg, p.fg, if p.dark { p.accent.blend(hsla(0., 0., 0., 0.35)) } else { p.accent.blend(hsla(0., 0., 1., 0.35)) });
        Some(div().absolute().bottom(px(84.)).left(px(self.left_w)).right(px(self.right_w)).flex().justify_center().child(
            v_flex().w(px(460.)).rounded(px(12.)).bg(bg).text_color(fg).overflow_hidden()
                .shadow(vec![BoxShadow { color: hsla(0., 0., 0., 0.22), offset: point(px(0.), px(8.)), blur_radius: px(24.), spread_radius: px(0.), inset: false }])
                .child(h_flex().h(px(44.)).px(px(14.)).gap(px(10.)).text_size(px(13.))
                    .child(Spinner::new().with_size(px(13.)).color(acc))
                    .child(div().flex_1().truncate().child(format!("{what} · {}", pd.slot.call.session_name())))
                    .child(h_flex().id("undo").gap(px(6.)).h(px(28.)).px(px(10.)).rounded(px(7.)).cursor_pointer().font_weight(FontWeight::MEDIUM)
                        .bg(fg.opacity(0.12)).hover(|s| s.bg(fg.opacity(0.2)))
                        .child("Undo").child(div().text_size(px(11.)).opacity(0.7).child("⌘Z"))
                        .on_click(self.act(Act::Undo, cx))))
                .child(div().h(px(3.)).w_full().child(div().h_full().bg(acc).with_animation(SharedString::from(format!("grace-{}", pd.gen)),
                    Animation::new(crate::app::GRACE), |d, t| d.w(relative(1. - t))))))
            .with_animation(SharedString::from(format!("pending-in-{}", pd.gen)), Animation::new(Duration::from_millis(200)).with_easing(ease()), |d, t| d.opacity(t).mb(px(-10. * (1. - t)))))
    }

    fn help_view(&self, p: &Pal, cx: &mut Context<Self>) -> impl IntoElement {
        let group = |title: &str, rows: &[(&str, &str)]| v_flex().gap(px(6.)).child(div().pb(px(2.)).text_size(px(12.)).font_weight(FontWeight::SEMIBOLD).text_color(p.muted).child(title.to_string()))
            .children(rows.iter().map(|(k, d)| h_flex().h(px(26.)).gap(px(10.)).child(div().w(px(92.)).flex_none().child(keys(p, k, false))).child(div().text_size(px(13.)).text_color(p.fg).child(d.to_string()))));
        div().absolute().inset_0().flex().items_center().justify_center().bg(p.scrim).occlude().id("help-scrim").on_click(self.act(Act::Help, cx))
            .child(v_flex().id("help").w(px(720.)).p(px(28.)).gap(px(22.)).rounded(px(16.)).bg(p.surface).border_1().border_color(p.border_strong)
                .shadow(vec![BoxShadow { color: hsla(0., 0., 0., if p.dark { 0.5 } else { 0.16 }), offset: point(px(0.), px(18.)), blur_radius: px(48.), spread_radius: px(-8.), inset: false }])
                .on_click(|_, _, cx| cx.stop_propagation())
                .child(h_flex().child(div().flex_1().text_size(px(18.)).font_weight(FontWeight::SEMIBOLD).child("Keyboard"))
                    .child(div().text_size(px(12.5)).text_color(p.muted).child("Letters and numbers work when no text field is focused")))
                .child(h_flex().items_start().gap(px(36.))
                    .child(v_flex().flex_1().gap(px(20.))
                        .child(group("Answer", &[("1 … 9", "Pick an option"), ("↑ ↓", "Move between options"), ("space", "Toggle the focused option"), ("O", "Something else"), ("X", "Clear the answer"), ("A", "Apply the assistant's suggestion"), ("⇧ A", "Use the asking agent's own picks")]))
                        .child(group("Send", &[("⌘ ↵", "Submit"), ("⌘ ⇧ ↵", "Send back"), ("⌘ Z", "Undo a send (5 s)")])))
                    .child(v_flex().flex_1().gap(px(20.))
                        .child(group("Move", &[("← →", "Previous / next question"), ("⌘ 1 … 9", "Jump to a call"), ("⌘ K", "Every action")]))
                        .child(group("Write", &[("N", "Note for the agent"), ("/", "Ask the assistant"), ("⌘ .", "Stop the reply"), ("esc", "Leave a text field")]))
                        .child(group("View", &[("⌘ \\", "Discussion panel"), ("⌘ ⇧ L", "Light / dark"), ("?", "This sheet")]))))
                .with_animation("help-in", Animation::new(Duration::from_millis(180)).with_easing(ease()), |d, t| d.opacity(t).mt(px(8. * (1. - t)))))
    }

    fn toast_view(&self, p: &Pal) -> Option<impl IntoElement> {
        let (t, at, ok) = self.toast.as_ref()?;
        Some(div().absolute().bottom(px(84.)).left(px(self.left_w)).right(px(self.right_w)).flex().justify_center().child(
            h_flex().gap(px(8.)).px(px(14.)).h(px(36.)).rounded_full().text_size(px(13.))
                .map(|d| if p.dark { d.bg(p.raised).border_1().border_color(p.border_strong).text_color(p.fg) } else { d.bg(p.fg).text_color(p.bg) })
                .shadow(vec![BoxShadow { color: hsla(0., 0., 0., 0.18), offset: point(px(0.), px(6.)), blur_radius: px(18.), spread_radius: px(0.), inset: false }])
                .when(*ok, |d| d.child(icon(IconName::CircleCheck, 14., if p.dark { p.green.blend(hsla(0., 0., 0., 0.4)) } else { p.green.blend(hsla(0., 0., 1., 0.3)) })))
                .child(t.clone())
                .with_animation(SharedString::from(format!("toast-{at:?}")), Animation::new(Duration::from_millis(220)).with_easing(ease()),
                    |d, x| d.opacity(x).mt(px(10. * (1. - x))))))
    }
}

fn ago(s: u64) -> String { if s < 60 { "just now".into() } else if s < 3600 { format!("{} min ago", s / 60) } else { format!("{} h ago", s / 3600) } }

impl Render for Huddle {
    fn render(&mut self, window: &mut Window, cx: &mut Context<Self>) -> impl IntoElement {
        let p = pal(cx);
        let has_call = self.cur().is_some();
        let vw = window.viewport_size().width;
        self.left_w = if self.calls.len() > 1 { if self.chat_open || vw < px(1000.) { 60. } else { 256. } } else { 0. };
        self.right_w = if has_call && self.chat_open { chat_w(vw, self.chat_width) } else { 0. };
        v_flex().size_full().relative().bg(p.bg).text_color(p.fg).font_family(UI_FONT)
            .track_focus(&self.focus)
            .capture_key_down(cx.listener(|this, e: &KeyDownEvent, window, cx| this.on_key(e, window, cx)))
            .on_modifiers_changed(cx.listener(|this, e: &ModifiersChangedEvent, _, cx| if this.cmd_held != e.modifiers.platform { this.cmd_held = e.modifiers.platform; cx.notify(); }))
            .on_mouse_move(cx.listener(|this, e: &MouseMoveEvent, window, cx| if this.drag_chat {
                this.chat_width = Some(f32::from(window.viewport_size().width - e.position.x));
                cx.notify();
            }))
            .on_mouse_up(MouseButton::Left, cx.listener(|this, _: &MouseUpEvent, _, cx| if this.drag_chat { this.drag_chat = false; this.save_ui(cx); cx.notify(); }))
            .child(self.titlebar(&p, cx))
            .child(h_flex().flex_1().min_h_0().items_start()
                .when(self.calls.len() > 1, |d| d.child(self.rail(&p, window, cx)))
                .map(|d| if has_call { d.child(self.call_view(&p, window, cx)) } else { d.child(self.idle(&p, window, cx)) })
                .when(has_call && self.chat_open, |d| d.child(self.chat_panel(&p, window, cx))))
            .when(self.palette.is_some(), |d| d.child(self.palette_view(&p, cx)))
            .when(self.help, |d| d.child(self.help_view(&p, cx)))
            .map(|d| match self.pending_view(&p, cx) { Some(v) => d.child(v), None => d.when_some(self.toast_view(&p), |d, t| d.child(t)) })
    }
}
