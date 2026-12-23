//! Views. The call is a sheet of paper on a warm desk: options pick with a springy selection puck
//! that flies between cards, and sending folds the whole sheet into the "Sent" pill.

use crate::look::{self, Look, BODY, LABEL, QUESTION, SMALL, TINY};
use crate::state::{Drawer, Field, Huddle, Outcome, Ui, efforts, model_label};
use huddle_core::{CallState, ChatMsg, MODELS};
use rune::{Color, Cursor, Cx, El, Icon, LoopSpec, ScrollSpec, Shape, Transition, Tx, canvas, col, el, icon, row, spacer, text};
use rune_kit::{Kit, Markdown, TextArea, TextInput};
use std::time::SystemTime;

const RAIL_FULL_FROM: f32 = 1000.0;
const RAIL_COMPACT: f32 = 76.0;

pub fn view(s: &Huddle, cx: &mut Cx<Huddle>) -> El {
    if s.icon { return app_icon(); }
    let l = Look::named(&s.prefs.theme);
    let k = l.kit();
    let inset = cx.titlebar_inset();
    let win_h = cx.window_layout_with("root", |r| r[3]).unwrap_or(700.0);
    cx.focus_ring(2.0, 2.0, l.accent.alpha(0.7));
    let mut layer = Vec::new();
    let body = match s.cur() {
        None => idle(s, &l),
        Some(u) => {
            // On a send the sheet's surface flies on as the pill; the words it carried leave at once.
            let mut r = row().key("body").w_full().grow(1.0).min_h(0.0)
                .transition(Transition::opacity()).transition_motion(rune::Curve::tween(0.32, rune::Easing::EASE_IN), rune::Curve::tween(0.12, rune::Easing::EASE_OUT));
            // The rail stays once there is history, so the layout doesn't jump as the queue drains to one.
            let show_rail = s.calls.len() > 1 || !s.sent.is_empty();
            // Rail, sheet and the always-open discussion share the window: the rail shrinks to a strip and the
            // discussion to its minimum as it narrows, and the sheet takes what is left.
            let metrics = move |w: f32| (if !show_rail { 0.0 } else if w < RAIL_FULL_FROM { RAIL_COMPACT } else { 252.0 }, (w * 0.30).clamp(280.0, 400.0));
            // 0: cramped (< 560 pt), 1: options only, 2: room for the preview beside them.
            let (room, _avail, rail_w, chat_w) = cx.window_layout_with("root", move |r| {
                let (rw, cw) = metrics(r[2]);
                let w = r[2] - rw - cw - 36.0;
                (if w >= 720.0 { 2u8 } else if w >= 560.0 { 1 } else { 0 }, w, rw, cw)
            }).unwrap_or((2, 700.0, 252.0, 340.0));
            let wide = room == 2;
            if show_rail { r = r.child(rail(s, &l, &k, rail_w < 100.0)); }
            r = r.child(sheet(s, u, &l, &k, wide, room == 0, win_h));
            r = r.child(chat(s, u, &l, &k, &mut layer, chat_w));
            r
        }
    };
    let mut root = col().key("root").w_full().h_full().fill(l.bg)
        // Question navigation keys mean the same thing whatever control holds focus.
        .on_key_preview(|s: &mut Huddle, e: &rune::KeyEvent, tx: &mut Tx| {
            // Space too: it picks the focused option even when a clicked button still holds focus.
            let nav = matches!(&e.key, rune::Key::Tab | rune::Key::Left | rune::Key::Right | rune::Key::Up | rune::Key::Down)
                || matches!(&e.key, rune::Key::Backspace | rune::Key::Delete)
                || matches!(&e.key, rune::Key::Text(t) if t == " " || (t.len() == 1 && t.chars().all(|c| c.is_ascii_digit())));
            if nav && !s.typing() && !s.back_open && !e.mods.cmd { crate::state::on_key(s, e, tx) } else { false }
        }).child(titlebar(s, &l, inset)).child(body);
    if s.theme_open { layer.push(theme_menu(s, &l)); }
    if s.quit_confirm { root = root.child(quit_sheet(s, &l)); }
    if s.back_open && let Some(u) = s.cur() { root = root.child(back_form(u, &l, &k, win_h)); }
    if let Some(t) = &s.toast { root = root.child(toast(s, t, &l)); }
    if s.help_open { root = root.child(help(&l)); }
    rune_kit::root(root, layer)
}

// ---------- small parts ----------

fn md_style(l: &Look, k: &Kit) -> rune_kit::MarkdownStyle {
    rune_kit::MarkdownStyle::from_kit(k).code_block(l.card, l.line_soft).code_block_radius(10.0).table(l.line_soft, l.ink.alpha(0.04))
        .heading_margin(1, 0.0, 8.0).heading_margin(2, 0.0, 8.0).heading_margin(3, 0.0, 6.0)
}

/// ⌘↵ submits and ⌘⇧↵ sends back from inside any text field.
fn cmd_enter(s: &mut Huddle, e: &rune::KeyEvent, tx: &mut Tx) -> bool {
    if e.key == rune::Key::Enter && e.mods.cmd { s.finish(e.mods.shift, tx); return true; }
    // While a send waits out its grace period, ⌘Z undoes the send even from inside a field.
    if e.key == rune::Key::Command('z') && s.pending.is_some() { s.undo(tx); return true; }
    false
}

fn ink(s: impl Into<String>, style: rune::TextStyle, c: Color) -> El { text(s.into()).font(style).color(c) }

/// Text whose `backtick` runs show as inline code chips, as the agent wrote them.
fn ticked(src: &str, style: rune::TextStyle, c: Color, l: &Look) -> El {
    if !src.contains('`') { return ink(src, style, c); }
    let (mut out, mut spans, mut code) = (String::new(), Vec::new(), None::<usize>);
    for ch in src.chars() {
        if ch == '`' {
            match code.take() {
                Some(a) => { let mut sp = rune::Span::new(a, out.len()); sp.mono = true; sp.size = Some(style.size * 0.88); sp.bg = Some(l.ink.alpha(0.07)); sp.bg_pad = 3.0; spans.push(sp); }
                None => code = Some(out.len()),
            }
        } else { out.push(ch); }
    }
    rune::rich(out, spans).font(style).color(c)
}

fn keycap(label: &str, l: &Look) -> El {
    row().h(18.0).min_w(18.0).px(5.0).radius(5.0).center().fill(l.sunk).border(1.0, l.line_soft)
        .child(ink(label, look::mono(10.5), l.ink3))
}

#[derive(Clone, Copy, PartialEq)]
enum Kind { Primary, Quiet, Ghost }

fn button(key: String, label: &str, ic: Option<&'static Icon>, kind: Kind, l: &Look) -> El {
    let (fill, fg, border) = match kind {
        Kind::Primary => (l.accent, l.on_accent, Color::TRANSPARENT),
        Kind::Quiet => (l.card, l.ink, l.line),
        Kind::Ghost => (Color::TRANSPARENT, l.ink2, Color::TRANSPARENT),
    };
    let mut b = row().key(key).h(32.0).px(12.0).gap(7.0).center_y().radius(9.0).fill(fill).border(1.0, border)
        .role("button").label(label.to_string()).focusable(true).cursor(Cursor::Pointer)
        .hover(if kind == Kind::Primary { Color::WHITE.alpha(0.10) } else { l.ink.alpha(0.05) })
        .press(l.ink.alpha(0.08)).press_scale(0.96);
    if kind == Kind::Primary { b = b.shadow(2.0, 8.0, l.accent.alpha(0.30)); }
    if let Some(i) = ic { b = b.child(icon(i, 14.0).color(fg)); }
    if label.is_empty() { b } else { b.child(ink(label, look::ui(13.0, 560.0), fg)) }
}

fn chip(key: String, label: &str, ic: &'static Icon, l: &Look) -> El {
    row().key(key).h(28.0).px(10.0).gap(6.0).center_y().radius(8.0).cursor(Cursor::Pointer).role("button").label(label.to_string())
        .hover(l.ink.alpha(0.05)).press(l.ink.alpha(0.08)).press_scale(0.96)
        .child(icon(ic, 13.0).color(l.ink3)).child(ink(label, SMALL, l.ink2))
}

/// A countdown ring that drains clockwise from twelve o'clock.
fn ring(frac: f32, c: Color, track: Color, size: f32) -> El {
    let r = size / 2.0 - 1.5;
    let pts = |from: f32, to: f32| -> Vec<[f32; 2]> {
        let n = 48;
        (0..=n).map(|i| {
            let a = (from + (to - from) * i as f32 / n as f32) * std::f32::consts::TAU - std::f32::consts::FRAC_PI_2;
            [size / 2.0 + r * a.cos(), size / 2.0 + r * a.sin()]
        }).collect()
    };
    let mut sh = Shape::new().stroke(pts(0.0, 1.0), 2.0, track);
    if frac > 0.004 { sh = sh.stroke(pts(1.0 - frac, 1.0), 2.0, c); }
    canvas(sh).size(size, size)
}

/// Share of the hour a call may wait that is still left.
fn frac_left(secs: i64) -> f32 { (secs as f32 / 3600.0).clamp(0.0, 1.0) }
fn ring_color(l: &Look, secs: i64) -> Color { if secs < 600 { l.time(secs) } else { l.accent } }

fn mins(secs: i64) -> String {
    if secs <= 0 { "Expired".into() } else if secs < 300 { format!("{}:{:02}", secs / 60, secs % 60) } else { format!("{} min", (secs + 59) / 60) }
}

fn ago(t: SystemTime) -> String {
    let s = SystemTime::now().duration_since(t).map(|d| d.as_secs()).unwrap_or(0);
    if s < 60 { "just now".into() } else if s < 3600 { format!("{} min ago", s / 60) } else { format!("{} h ago", s / 3600) }
}

// ---------- titlebar ----------

fn titlebar(s: &Huddle, l: &Look, inset: f32) -> El {
    let waiting = s.waiting();
    let mut r = row().key("titlebar").w_full().h(44.0).pl(inset.max(12.0) + 12.0).pr(12.0).gap(10.0).center_y().window_drag()
        .child(ink("Huddle", look::ui(13.0, 620.0), l.ink2));
    if waiting > 0 {
        r = r.child(row().key("waiting").h(20.0).px(8.0).radius(10.0).center().fill(l.accent_soft)
            .transition(Transition::scale(0.8).combined(Transition::opacity())).motion(look::POP)
            .child(row().gap(4.0).center_y()
                // The count rolls like an odometer as calls land and leave.
                .child(rune_kit::RollingText::new("waiting-n", waiting.to_string()).value(waiting as f64)
                    .font(look::nums(11.5, 650.0)).color(l.accent_ink).spring(look::POP).build(&l.kit()))
                .child(ink("waiting", look::ui(11.5, 600.0), l.accent_ink))));
    }
    r = r.child(spacer());
    r = r.child(row().key("theme-btn").size(24.0, 24.0).radius(12.0).center().cursor(Cursor::Pointer).role("button").label("Theme")
        .has_popup(rune::HasPopup::Menu).expanded(s.theme_open).help("Theme")
        .hover(l.ink.alpha(0.06)).press_scale(0.92).on_press(|s: &mut Huddle| s.theme_open = !s.theme_open)
        .child(icon(&look::PALETTE, 14.0).color(l.ink3)));
    r = r.child(row().key("help-toggle").size(24.0, 24.0).radius(12.0).border(1.0, l.line).center().cursor(Cursor::Pointer).role("button").label("Keyboard shortcuts")
        .hover(l.ink.alpha(0.06)).press_scale(0.92).on_press(|s: &mut Huddle| s.help_open = !s.help_open)
        .child(ink("?", look::ui(13.0, 650.0), l.ink3)));
    r
}

// ---------- inbox rail ----------

fn rail(s: &Huddle, l: &Look, k: &Kit, compact: bool) -> El {
    let mut c = col().key("rail-list").w_full().px(10.0).gap(4.0);
    for (i, u) in s.calls.iter().enumerate().filter(|(_, u)| s.matches_filter(u)) {
        let sel = s.sel == Some(u.id);
        let id = u.id;
        let secs = u.call.remaining_secs();
        let live = u.call.live();
        let mut card = row().key(format!("rail-{id}")).w_full().px(10.0).py(10.0).gap(10.0).radius(12.0).cursor(Cursor::Pointer)
            .role("tab").label(u.call.session_name()).checked(sel)
            .hover(l.ink.alpha(0.04)).press_scale(0.98)
            .transition(Transition::offset(-16.0, 0.0).combined(Transition::opacity())).motion(look::GLIDE)
            .on_press(move |s: &mut Huddle| s.select_call(id));
        if sel {
            card = card.child(el().key("rail-puck").matched("rail-puck").matched_in_place().absolute(0.0, 0.0).w_full().h_full()
                .radius(12.0).fill(l.card).shadow(1.0, 6.0, l.shadow).matched_motion(look::PICK));
        }
        let frac = frac_left(secs);
        let state_line = match u.call.state {
            CallState::Cancelled => ink("Agent stopped waiting", SMALL, l.red),
            CallState::Expired => ink("Expired", SMALL, l.red),
            // Two calls from the same place tell themselves apart by session id.
            _ if s.calls.iter().filter(|o| o.call.session_name() == u.call.session_name()).count() > 1 =>
                ink(format!("{} · {}", u.call.short_id(), u.call.request.branch), SMALL, l.ink3).truncate(),
            _ => ink(format!("{} · {}", u.call.repo(), u.call.request.branch), SMALL, l.ink3).truncate(),
        };
        if compact {
            // A strip: the countdown ring over the answered count; the name is in the tooltip.
            card = card.help(format!("{}  ⌘{}", u.call.session_name(), i + 1)).child(col().w_full().items_center().gap(6.0)
                .child(ring(if live { frac } else { 0.0 }, ring_color(l, secs), l.line, 20.0))
                .child(row().h(18.0).px(6.0).radius(9.0).center().fill(l.ink.alpha(0.06))
                    .child(ink(format!("{}/{}", u.call.answered_count(), u.n()), look::nums(10.5, 650.0), l.ink3)))
                .child(if !u.seen && !sel { el().key("new-dot").size(7.0, 7.0).radius(3.5).fill(l.accent) } else { el() }));
            c = c.child(card);
            continue;
        }
        card = card
            .child(col().pt(2.0).child(ring(if live { frac } else { 0.0 }, ring_color(l, secs), l.line, 18.0)))
            .child(col().grow(1.0).shrink().min_w(0.0).gap(2.0)
                .child(ink(u.call.session_name(), look::ui(13.5, if sel { 600.0 } else { 520.0 }), l.ink).wrap().max_lines(2))
                .child(state_line))
            .child(col().gap(8.0).items_center()
                .child(row().h(18.0).px(6.0).radius(9.0).center().fill(l.ink.alpha(0.06)).help(format!("⌘{}", i + 1))
                    .child(ink(format!("{}/{}", u.call.answered_count(), u.n()), look::nums(10.5, 650.0), l.ink3)))
                .child(if !u.seen && !sel { el().key("new-dot").size(7.0, 7.0).radius(3.5).fill(l.accent) }
                       else if u.call.threads.iter().any(|t| !t.is_empty()) { icon(&look::CHAT, 11.0).key("discussed").color(l.ink3) } else { el() }));
        c = c.child(card);
    }
    let mut r = col().key("rail").w(if compact { RAIL_COMPACT } else { 252.0 }).h_full().min_h(0.0).pt(4.0)
        .transition(Transition::offset(-24.0, 0.0).combined(Transition::opacity())).motion(look::GLIDE)
        .child(if compact { el().h(8.0) } else { ink("Waiting", TINY, l.ink3).px(18.0).py(6.0) });
    if !compact && s.calls.len() >= crate::state::FILTER_FROM || !s.filter.text.is_empty() {
        let shown = s.calls.iter().filter(|u| s.matches_filter(u)).count();
        r = r.child(col().key("filter").px(10.0).pb(6.0).gap(4.0)
            .transition(Transition::offset(0.0, -6.0).combined(Transition::opacity())).motion(look::GLIDE)
            .child(TextInput::new(&s.filter).label("Filter waiting calls").placeholder("Filter  ⌘F").width(None).leading_icon(&look::SEARCH)
                .trailing(if s.filter.text.is_empty() { el() } else {
                    row().key("filter-clear").size(18.0, 18.0).radius(9.0).center().cursor(Cursor::Pointer).role("button").label("Clear filter")
                        .hover(l.ink.alpha(0.08)).on_press(|s: &mut Huddle| s.filter = rune::TextEdit::new(""))
                        .child(icon(&look::CLOSE, 11.0).color(l.ink3)) })
                .on_edit(|s: &mut Huddle| &mut s.filter)
                .on_submit(|s: &mut Huddle, tx: &mut Tx| {
                    // Return opens the first match.
                    if let Some(id) = s.calls.iter().find(|u| s.matches_filter(u)).map(|u| u.id) { s.select_call(id); }
                    tx.blur();
                })
                .build(k).key("field-filter"))
            .child(if s.filter.text.trim().is_empty() { el() } else {
                let hidden = s.cur().is_some_and(|u| !s.matches_filter(u));
                ink(format!("{shown} of {}{}", s.calls.len(), if hidden { " · open call hidden" } else { "" }), SMALL, l.ink3).px(4.0) }));
    }
    r = r
        .child(col().key("rail-scroll").w_full().grow(1.0).min_h(0.0).scroll(ScrollSpec::default()).scroll_edge_fade(14.0).child(c));
    if !compact && !s.sent.is_empty() {
        let mut f = col().key("rail-sent").w_full().px(10.0).pb(8.0).gap(2.0).child(ink("Sent", TINY, l.ink3).px(8.0).pt(10.0).pb(2.0));
        for x in s.sent.iter().take(3) { f = f.child(sent_row(s, x, l, true)); }
        r = r.child(f);
    }
    r
}

// ---------- the sheet ----------

fn sheet(s: &Huddle, u: &Ui, l: &Look, k: &Kit, wide: bool, cramped: bool, win_h: f32) -> El {
    let id = u.id;
    let qi = u.qi;
    let live = u.call.live();
    // Without room beside the options, a question with previews gets a dock of reserved height above the bar.
    let dock = !wide && !u.review && u.any_preview(qi);
    let mut content = col().key("content").w_full().max_w(880.0).px(if cramped { 20.0 } else { 36.0 }).pt(if dock { 12.0 } else { 28.0 }).pb(if dock { 16.0 } else { 112.0 }).gap(if dock { 12.0 } else { 20.0 })
        // The countdown stays in view while a long question, note or drawer scrolls under it.
        .child(header(u, l, wide, cramped).key("head").fill(l.card).py(8.0).sticky_top(0.0)
            .stuck_shadow(rune::Shadow { x: 0.0, y: 6.0, blur: 12.0, spread: -6.0, color: l.shadow, inset: false }));
    if !live { content = content.child(stopped_banner(u, l)); }
    if u.n() > 1 { content = content.child(stepper(s, u, l)); }
    content = content.child(if u.review && u.n() > 1 { review(u, l) } else { question(u, qi, l, k, wide) });

    let scroll = col().key(format!("scroll-{id}")).w_full().grow(1.0).min_h(0.0).items_center()
        .scroll(ScrollSpec::default()).scroll_edge_fade(18.0).scroll_margin(if dock { 16.0 } else { 92.0 }).child(content);

    let surface = el().key(format!("surface-{id}")).matched(format!("call-{id}").as_str()).matched_in_place().matched_motion(look::FLIGHT)
        .absolute(0.0, 0.0).w_full().h_full().radius(18.0).fill(l.card).shadow(6.0, 28.0, l.shadow).border(1.0, l.line_soft);

    col().key(format!("sheet-{id}")).grow(1.0).h_full().min_w(0.0).mx(12.0).mb(12.0)
        .transition(Transition::scale(0.985).combined(Transition::opacity())).motion(look::GLIDE)
        .child(surface)
        .child(col().key("sheet-body").w_full().h_full().radius(18.0).clip_rounded(18.0)
            .child(scroll)
            .child(if dock { preview_dock(u, qi, l, k, cramped, (win_h * 0.2).clamp(100.0, 210.0)) } else { el() })
            .child(bottom_bar(u, l, cramped)))
}

/// The call's title first; repo, branch and session id give way as the sheet narrows.
fn header(u: &Ui, l: &Look, wide: bool, cramped: bool) -> El {
    let secs = u.call.remaining_secs();
    let live = u.call.live();
    let titled = !u.call.request.title.is_empty();
    let meta = row().gap(6.0).center_y().shrink().min_w(0.0)
        .child({ let t = ink(u.call.session_name(), look::ui(13.0, 600.0), l.ink2).shrink(); if cramped { t.wrap().max_lines(2) } else { t.truncate() } })
        .child(if titled && !cramped { ink("·", SMALL, l.ink3) } else { el() })
        .child(if titled && !cramped { ink(u.call.repo(), SMALL, l.ink3) } else { el() })
        .child(if wide { icon(&look::BRANCH, 12.0).color(l.ink3) } else { el() })
        .child(if wide { ink(u.call.request.branch.clone(), SMALL, l.ink3).truncate() } else { el() })
        .child(if wide { ink(u.call.short_id(), look::mono(11.5), l.ink3) } else { el() });
    let clock = row().key("clock").gap(8.0).center_y().h(30.0).px(10.0).radius(15.0).fill(l.sunk)
        .role("timer").label(format!("{} left", mins(secs)))
        .child(ring(if live { frac_left(secs) } else { 0.0 }, ring_color(l, secs), l.line, 16.0))
        .child(ink(if live { if secs > 0 { format!("{} left", mins(secs)) } else { mins(secs) } } else if u.call.state == CallState::Expired { "Expired".into() } else { "Stopped".into() }, look::nums(12.0, 600.0), l.time(if live { secs } else { 0 })));
    // The one way into the send-back form for the whole call, on every question and on Review.
    let back = if live {
        button("send-back".into(), if cramped { "" } else { "Send back…" }, Some(&look::UNDO), Kind::Quiet, l)
            .label("Send back…").help("Send back to the agent  ⌘⇧↵").on_press(|s: &mut Huddle| s.open_back(None))
    } else { el() };
    row().w_full().gap(if cramped { 8.0 } else { 12.0 }).center_y()
        .child(row().grow(1.0).shrink().min_w(0.0).child(meta))
        .child(clock)
        .child(back)
}

fn stopped_banner(u: &Ui, l: &Look) -> El {
    let id = u.id;
    let msg = if u.call.state == CallState::Expired { "This question expired and the agent moved on. It files itself under Sent in a few seconds." }
              else { "The agent stopped waiting. Answers can no longer be sent." };
    row().key("stopped").w_full().px(14.0).py(10.0).gap(12.0).center_y().radius(12.0).fill(l.red.alpha(0.09))
        .transition(Transition::offset(0.0, -8.0).combined(Transition::opacity()))
        .child(icon(&look::CLOSE, 14.0).color(l.red))
        .child(ink(msg, BODY, l.ink).grow(1.0).shrink().wrap())
        .child(button(format!("dismiss-{id}"), "Dismiss", None, Kind::Quiet, l).on_press(move |s: &mut Huddle| s.remove(id)))
}

fn stepper(s: &Huddle, u: &Ui, l: &Look) -> El {
    let id = u.id;
    let mut r = row().key("stepper").gap(6.0).center_y().role("tablist").label("Questions");
    for i in 0..u.n() {
        let cur = i == u.qi && !u.review;
        let done = u.call.answered(i);
        let flagged = u.call.q[i].flagged;
        let mut c = row().key(format!("step-{i}")).h(30.0).px(10.0).gap(7.0).center_y().radius(15.0).cursor(Cursor::Pointer)
            .role("tab").label(u.call.header(i)).checked(cur).hover(l.ink.alpha(0.04)).press_scale(0.96)
            .on_press(move |s: &mut Huddle| { s.nudge = None; if let Some(u) = s.ui_mut(id) { u.qi = i; u.review = false; u.hover = None; } });
        if cur {
            c = c.child(el().key("step-puck").matched(format!("step-puck-{id}").as_str()).matched_in_place().matched_motion(look::PICK)
                .absolute(0.0, 0.0).w_full().h_full().radius(15.0).fill(l.ink.alpha(if l.dark { 0.10 } else { 0.07 })));
        }
        let badge = if flagged {
            row().key("b").size(16.0, 16.0).radius(8.0).center().fill(l.amber.alpha(0.18)).child(icon(&look::UNDO, 10.0).color(l.amber))
        } else if done {
            row().key("b").size(16.0, 16.0).radius(8.0).center().fill(l.green).motion(look::POP).transition(Transition::scale(0.3))
                .child(icon(&look::CHECK, 11.0).color(l.card))
        } else {
            row().key("n").size(16.0, 16.0).radius(8.0).center().border(1.2, l.line).child(ink(format!("{}", i + 1), look::nums(9.5, 650.0), l.ink3))
        };
        c = c.child(badge).child(ink(u.call.header(i), look::ui(12.5, if cur { 600.0 } else { 520.0 }), if cur { l.ink } else { l.ink2 }));
        if s.nudge == Some((id, i)) && !cur {
            // The next step, gently pointed out after a pick (instead of jumping there).
            c = c.child(next_hint(l));
        }
        if u.unread[i] { c = c.child(el().key("unread").size(6.0, 6.0).radius(3.0).fill(l.accent)); }
        else if !u.call.threads[i].is_empty() { c = c.child(icon(&look::CHAT, 11.0).key("discussed").color(l.ink3)); }
        r = r.child(c);
    }
    let on = u.review;
    let mut c = row().key("step-review").h(30.0).px(10.0).gap(7.0).center_y().radius(15.0).cursor(Cursor::Pointer)
        .role("tab").label("Review").checked(on).hover(l.ink.alpha(0.04)).press_scale(0.96)
        .on_press(move |s: &mut Huddle| { s.nudge = None; if let Some(u) = s.ui_mut(id) { u.review = true; } });
    if s.nudge == Some((id, u.n())) && !on {
        c = c.child(next_hint(l));
    }
    if on {
        c = c.child(el().key("step-puck").matched(format!("step-puck-{id}").as_str()).matched_in_place().matched_motion(look::PICK)
            .absolute(0.0, 0.0).w_full().h_full().radius(15.0).fill(l.ink.alpha(if l.dark { 0.10 } else { 0.07 })));
    }
    let r = r.child(el().w(1.0).h(16.0).fill(l.line).mx(2.0))
        .child(c.child(icon(&look::CHECKLIST, 13.0).color(if on { l.ink } else { l.ink3 }))
            .child(ink("Review", look::ui(12.5, if on { 600.0 } else { 520.0 }), if on { l.ink } else { l.ink2 })));
    // Many or long question names scroll sideways instead of clipping Review.
    el().key("stepper-scroll").w_full().scroll_x().scroll_edge_fade(16.0).child(r)
}

/// A small accent arrow on the chip that comes next. Only the current chip is ever tinted or ringed,
/// so the highlighted tab is always the question on screen.
fn next_hint(l: &Look) -> El {
    icon(&look::CHEVRON, 11.0).key("next-hint").color(l.accent)
        .transition(Transition::offset(-4.0, 0.0).combined(Transition::opacity())).motion(look::POP)
}

/// Every question and what will be sent for it, on one page; a row jumps back to its question.
fn review(u: &Ui, l: &Look) -> El {
    let id = u.id;
    let mut c = col().key(format!("review-{id}")).w_full().gap(6.0)
        .transition(Transition::offset(0.0, 10.0).combined(Transition::opacity())).motion(look::GLIDE)
        .child(ink("Before you send", QUESTION, l.ink))
        .child(ink("This is what the agent will get. Click a row or press its number to change it; Return sends.", BODY, l.ink2).mb(12.0));
    for i in 0..u.n() {
        let st = &u.call.q[i];
        let ans = look::bare(&u.call.answer_text(i));
        let (txt, tint) = if st.flagged && !st.reason.trim().is_empty() { (format!("Sent back: {}", st.reason.trim()), l.amber) }
                          else if ans.is_empty() { ("Skipped".to_string(), l.ink3) } else { (ans, l.ink) };
        let mut row_ = row().key(format!("rv-{i}")).w_full().px(14.0).py(12.0).gap(14.0).items_center().radius(12.0)
            .border(1.0, l.line_soft).cursor(Cursor::Pointer).role("button").label(format!("Change {}", u.call.header(i)))
            .hover(l.ink.alpha(0.035)).press_scale(0.985)
            .on_press(move |s: &mut Huddle| if let Some(u) = s.ui_mut(id) { u.qi = i; u.review = false; u.hover = None; })
            .child(row().size(22.0, 22.0).radius(11.0).center().fill(if tint == l.ink { l.green } else { l.ink.alpha(0.06) })
                .child(if tint == l.ink { icon(&look::CHECK, 12.0).color(l.card) } else { ink(format!("{}", i + 1), look::nums(10.5, 650.0), l.ink3) }));
        let mut body = col().grow(1.0).shrink().min_w(0.0).gap(3.0)
            .child(ink(format!("{} · {}", i + 1, u.call.header(i)), TINY, l.ink3))
            .child(ticked(&txt, look::ui(14.5, 560.0), tint, l).wrap());
        if !st.note.trim().is_empty() {
            body = body.child(row().gap(6.0).items_start().child(icon(&look::NOTE, 11.0).color(l.ink3).mt(3.0)).child(ink(st.note.trim().to_string(), SMALL, l.ink2).wrap()));
        }
        row_ = row_.child(body).child(icon(&look::CHEVRON, 12.0).color(l.ink3));
        c = c.child(row_);
    }
    c
}

fn question(u: &Ui, qi: usize, l: &Look, k: &Kit, wide: bool) -> El {
    let q = &u.call.request.questions[qi];
    let multi = u.call.multi(qi);
    let hint = if multi { "Choose any" } else { "Pick one" };
    let mut sub = row().gap(8.0).center_y();
    if u.n() == 1 { sub = sub.child(ink(u.call.header(qi), TINY, l.accent_ink)).child(ink("·", TINY, l.ink3)); }
    let head = col().gap(6.0)
        .child(ticked(&q.question, QUESTION, l.ink, l).wrap())
        .child(sub.child(ink(hint, TINY, l.ink3)).child(clear_chip(u, qi, l)));
    let beside = u.any_preview(qi) && wide;
    let opts = options(u, qi, l, k, beside);
    let below = drawer(u, qi, l, k);
    let left = col().grow(1.0).shrink().min_w(0.0).gap(14.0).child(opts).child(below);
    let body = if beside {
        row().w_full().gap(18.0).items_start().child(left).child(preview(u, qi, l, k, true))
    } else if u.any_preview(qi) {
        left
    } else {
        row().w_full().child(left.max_w(640.0))
    };
    col().key(format!("q-{}-{qi}", u.id)).w_full().gap(18.0)
        .transition(Transition::offset(0.0, 10.0).combined(Transition::opacity())).motion(look::GLIDE)
        .child(head).child(body)
}

/// "Clear answer": only while the question has a pick or typed text.
fn clear_chip(u: &Ui, qi: usize, l: &Look) -> El {
    let id = u.id;
    if !u.call.live() || !(u.call.answered(qi) || !u.call.q[qi].picked.is_empty() || !u.other[qi].text.is_empty()) { return el(); }
    chip(format!("clear-{id}"), "Clear answer", &look::CLOSE, l).help("Clear answer  ⌫")
        .transition(Transition::scale(0.9).combined(Transition::opacity())).motion(look::POP)
        .on_press(move |s: &mut Huddle| s.clear_answer(id, qi))
}

fn options(u: &Ui, qi: usize, l: &Look, k: &Kit, wide: bool) -> El {
    let tag_previews = !wide;
    let id = u.id;
    let q = &u.call.request.questions[qi];
    let multi = u.call.multi(qi);
    let picked = &u.call.q[qi].picked;
    let sugg = u.suggested(qi).map(|p| p.options.clone()).unwrap_or_default();
    let live = u.call.live();
    let n = q.options.len();
    let mut c = col().key(format!("opts-{id}-{qi}")).w_full().gap(6.0)
        .role(if multi { "group" } else { "radiogroup" }).label(q.question.clone());
    for oi in 0..=n {
        let other = oi == n;
        let on = picked.contains(&oi);
        let focus = u.focus[qi] == oi;
        let (label, desc) = if other { ("Something else".to_string(), Some("Write your own answer".to_string())) }
                            else { (q.options[oi].label.clone(), q.options[oi].description.clone().filter(|d| !d.is_empty())) };
        let previewable = !other && has_preview(q, oi);
        let mut card = row().key(format!("opt-{oi}")).w_full().px(14.0).py(11.0).gap(12.0).items_start().radius(14.0)
            .role(if multi { "checkbox" } else { "radio" }).label(label.clone()).checked(on).focusable(true)
            .cursor(Cursor::Pointer).hover(l.ink.alpha(0.035)).press_scale(0.985).motion(look::PICK)
            .on_press_tx(move |s: &mut Huddle, tx: &mut Tx| s.pick(id, qi, oi, tx))
            .on_hover_change(move |s: &mut Huddle, h: bool, _tx: &mut Tx| {
                let t = s.clock;
                let Some(u) = s.ui_mut(id) else { return };
                if h {
                    // An option with nothing to preview leaves the dock as it was.
                    if previewable { u.hover = Some((qi, oi)); }
                    u.hover_off = None;
                    // Beside the options the preview pane follows the pointer; it moves nothing, so it may.
                    if wide { u.focus[qi] = oi; }
                } else if u.hover.is_some() {
                    // Leaving a row only lets go after a beat: the next row's enter cancels it, so the gap between rows is calm.
                    u.hover_off = Some(t + 0.15);
                }
            });
        if !on {
            // Focus is a ring only; tint and a filled check belong to selection.
            card = card.fill(l.card).border(if focus { 2.0 } else { 1.0 }, if focus { l.accent.alpha(0.45) } else { l.line_soft })
                .shadow(1.0, 0.0, l.ink.alpha(if l.dark { 0.0 } else { 0.04 }));
        }
        // The selection puck: in single-select it flies from card to card on a spring.
        if on {
            let mut puck = el().key("puck").absolute(0.0, 0.0).w_full().h_full().radius(14.0).fill(l.accent_soft).border(1.5, l.accent);
            if multi {
                puck = puck.transition(Transition::scale(0.96).combined(Transition::opacity())).motion(look::PICK);
            } else {
                puck = puck.matched(format!("puck-{id}-{qi}").as_str()).matched_in_place().matched_motion(look::PICK);
            }
            card = card.child(puck);
        }
        let mark = if on {
            let m = if multi { row().size(22.0, 22.0).radius(6.0) } else { row().size(22.0, 22.0).radius(11.0) };
            m.key("mark-on").center().fill(l.accent).motion(look::POP).transition(Transition::scale(0.4).combined(Transition::opacity()))
                .child(icon(&look::CHECK, 14.0).color(l.on_accent))
        } else {
            row().key("mark-off").size(22.0, 22.0).radius(if multi { 6.0 } else { 11.0 }).center().border(1.2, l.line).fill(l.card)
                .child(ink(format!("{}", oi + 1), look::nums(11.0, 650.0), l.ink3))
        };
        let mut texts = col().grow(1.0).shrink().min_w(0.0).gap(3.0)
            .child(row().gap(8.0).center_y().flex_wrap()
                .child(ticked(label.trim_end_matches("(Recommended)").trim_end(), LABEL, l.ink, l).shrink().wrap())
                .child(if label.ends_with("(Recommended)") {
                    row().key("rec").h(20.0).px(7.0).center().radius(10.0).border(1.0, l.line).child(ink("Recommended", look::ui(11.0, 600.0), l.ink3))
                } else { el() })
                .child(if sugg.contains(&oi) && !other { suggested_tag(l) } else { el() })
                .child(if tag_previews && !other && has_preview(q, oi) { ink("Preview", TINY, l.ink3).key("has-preview") } else { el() }));
        if let Some(d) = desc { texts = texts.child(ticked(&d, BODY, l.ink2, l).wrap()); }
        if other && on {
            texts = texts.child(
                TextInput::new(&u.other[qi]).label("Your own answer").placeholder("Type your answer").width(None)
                    .on_edit(move |s: &mut Huddle| s.field(id, Field::Other, qi))
                    .on_change(move |s: &mut Huddle, _: &mut Tx| s.synced(id, Field::Other, qi)).on_key(cmd_enter)
                    .on_submit(|_: &mut Huddle, tx: &mut Tx| tx.blur())
                    .build(k).key(format!("field-other-{id}-{qi}")).mt(6.0)
                    .transition(Transition::offset(0.0, -6.0).combined(Transition::opacity())));
        }
        card = card.child(mark).child(texts);
        if !live { card = card.opacity(0.6); }
        c = c.child(card);
    }
    c
}

fn has_preview(q: &huddle_core::wire::Question, oi: usize) -> bool {
    q.options.get(oi).and_then(|o| o.preview.as_deref()).is_some_and(|p| !p.trim().is_empty())
}

/// The preview dock: a fixed-height panel above the answer bar. It shows the option under the pointer, else the
/// keyboard focus or pick, so hovering moves no row and covers none; its content cross-fades in place.
fn preview_dock(u: &Ui, qi: usize, l: &Look, k: &Kit, cramped: bool, height: f32) -> El {
    let q = &u.call.request.questions[qi];
    let shown = u.preview(qi);
    let content = match shown {
        Some((oi, src)) => col().key(format!("dockpv-{oi}")).w_full().h_full().min_h(0.0)
            .transition(Transition::blur_replace()).motion(look::GLIDE)
            .child(ink(format!("Preview of {}", look::bare(&q.options[oi].label)), TINY, l.ink3).px(16.0).pt(10.0).pb(4.0).truncate())
            .child(col().w_full().grow(1.0).min_h(0.0).px(16.0).pb(12.0).scroll(ScrollSpec::default()).scroll_edge_fade(14.0)
                .child(Markdown::new(src).scroll_wide(true).wrap_code(false)
                    .diff_frame(|card, _| el().w_full().radius(10.0).clip_rounded(10.0).scroll_x().scroll_edge_fade(20.0).child(card))
                    .render(&md_style(l, k)))),
        None => col().key("dockpv-none").w_full().h_full().center().gap(4.0)
            .transition(Transition::blur_replace()).motion(look::GLIDE)
            .child(ink("Hover or focus an option to preview it", look::ui(12.5, 560.0), l.ink3)),
    };
    let panel = col().key(format!("dock-{}-{qi}", u.id)).w_full().max_w(880.0).h(height).radius(14.0).fill(l.sunk).border(1.0, l.line_soft)
        .clip_rounded(14.0).role("region").label("Preview").child(content);
    // 76 pt below: the answer bar's 68 plus a gap, so the dock sits just above it.
    row().key("dock").w_full().justify_center().px(if cramped { 20.0 } else { 36.0 }).pt(8.0).pb(76.0)
        .transition(Transition::offset(0.0, 10.0).combined(Transition::opacity())).motion(look::GLIDE)
        .child(panel)
}

fn suggested_tag(l: &Look) -> El {
    row().key("suggested").h(20.0).px(7.0).gap(4.0).center_y().radius(10.0).fill(l.accent_soft)
        .transition(Transition::scale(0.6).combined(Transition::opacity())).motion(look::POP)
        .child(icon(&look::SPARK, 10.0).color(l.accent_ink))
        .child(ink("Suggested", look::ui(11.0, 620.0), l.accent_ink))
}

fn preview(u: &Ui, qi: usize, l: &Look, k: &Kit, beside: bool) -> El {
    let q = &u.call.request.questions[qi];
    let body = match u.preview(qi) {
        Some((oi, src)) => col().key(format!("pv-{oi}")).w_full().gap(10.0)
            .transition(Transition::blur_replace()).motion(look::GLIDE)
            .child(if src.trim_start().starts_with('#') { el() } else { ink(q.options[oi].label.clone(), TINY, l.ink3) })
            .child(Markdown::new(src).scroll_wide(true).wrap_code(false)
                // Diff lines stay whole and scroll sideways, like the code blocks.
                .diff_frame(|card, _| el().w_full().radius(10.0).clip_rounded(10.0).scroll_x().scroll_edge_fade(20.0).child(card))
                .render(&md_style(l, k))),
        None => col().key("pv-none").w_full().py(20.0).center().gap(4.0)
            .transition(Transition::blur_replace()).motion(look::GLIDE)
            .child(ink("No preview for this option", look::ui(12.5, 560.0), l.ink3)),
    };
    let c = col().key(format!("preview-{}-{qi}", u.id));
    let c = if beside { c.w_frac(0.46).shrink().min_w(260.0) } else { c.grow(1.0).shrink().min_w(0.0) };
    c.max_h(520.0).radius(14.0).fill(l.sunk).border(1.0, l.line_soft).padding(16.0).scroll(ScrollSpec::default()).scroll_edge_fade(16.0)
        .role("region").label("Preview").child(body)
}

fn drawer(u: &Ui, qi: usize, l: &Look, k: &Kit) -> El {
    let id = u.id;
    if !u.call.live() { return el(); }
    let st = &u.call.q[qi];
    match u.drawer {
        Drawer::None => {
            let note_label = if st.note.trim().is_empty() { "Add a note" } else { "Edit note" };
            row().key("drawer-closed").gap(4.0).center_y()
                .child(chip(format!("note-open-{id}"), note_label, &look::NOTE, l)
                    .on_press_tx(move |s: &mut Huddle, tx: &mut Tx| { if let Some(u) = s.ui_mut(id) { u.drawer = Drawer::Note; u.note[qi].focused = true; } tx.scroll_into_view("drawer-note"); }))
                .child(keycap("n", l))
        }
        Drawer::Note => {
            let can = u.call.can_draft(qi);
            let mut actions = row().gap(6.0).center_y()
                .child(ink("Sent with your answer as a note to the agent.", SMALL, l.ink3).grow(1.0).shrink().wrap());
            if st.drafting {
                actions = actions.child(busy(l, "Drafting from the discussion"));
            } else if can {
                actions = actions.child(chip(format!("draft-note-{id}"), "Draft from discussion", &look::SPARK, l)
                    .on_press_tx(move |s: &mut Huddle, tx: &mut Tx| { s.draft_note(id, qi); tx.scroll_into_view("drawer-note"); }));
            }
            if st.drafted && st.note_backup.is_some() {
                actions = actions.child(chip(format!("undo-draft-{id}"), "Undo draft", &look::UNDO, l)
                    .on_press(move |s: &mut Huddle| if let Some(u) = s.ui_mut(id) { u.call.undo_draft(qi); let n = u.call.q[qi].note.clone(); u.note[qi].replace_text(n); }));
            }
            panel("drawer-note", "Note", &look::NOTE, l.ink2, l, id)
                .child(TextArea::new(&u.note[qi]).label(format!("Note for {}", u.call.header(qi))).placeholder("Why this answer, constraints, anything the agent should know").width(None).auto_grow(2, 8).reveal_caret_on_focus(true)
                    .on_edit(move |s: &mut Huddle| s.field(id, Field::Note, qi))
                    .on_change(move |s: &mut Huddle, _: &mut Tx| s.synced(id, Field::Note, qi))
                    .on_key(move |s: &mut Huddle, e: &rune::KeyEvent, tx: &mut Tx| {
                        // Up on the note's first line goes back to the options.
                        if e.key == rune::Key::Up && !e.mods.cmd && !e.mods.alt && !e.mods.shift {
                            let Some(u) = s.ui_mut(id) else { return false };
                            let ed = &u.note[qi];
                            if !ed.text[..ed.focus.min(ed.text.len())].contains('\n') {
                                u.focus[qi] = u.opts(qi);
                                u.note[qi].focused = false;
                                tx.blur();
                                return true;
                            }
                        }
                        cmd_enter(s, e, tx)
                    })
                    .build(k).key(format!("field-note-{id}-{qi}")))
                .child(actions)
        }
    }
}

fn panel(key: &str, title: &str, ic: &'static Icon, tint: Color, l: &Look, id: u64) -> El {
    col().key(key.to_string()).w_full().gap(10.0).padding(14.0).radius(14.0).fill(l.sunk).border(1.0, l.line_soft)
        .transition(Transition::offset(0.0, -8.0).combined(Transition::opacity())).motion(look::GLIDE)
        .child(row().gap(8.0).center_y()
            .child(icon(ic, 14.0).color(tint))
            .child(ink(title, look::ui(13.0, 600.0), l.ink).grow(1.0))
            .child(row().key("drawer-close").size(24.0, 24.0).radius(6.0).center().cursor(Cursor::Pointer).role("button").label("Close")
                .hover(l.ink.alpha(0.06)).on_press(move |s: &mut Huddle| if let Some(u) = s.ui_mut(id) { u.drawer = Drawer::None; })
                .child(icon(&look::CLOSE, 12.0).color(l.ink3))))
}

fn busy(l: &Look, what: &str) -> El {
    row().key("busy").gap(7.0).center_y()
        .child(el().size(7.0, 7.0).radius(3.5).fill(l.accent).looping(LoopSpec::opacity(1.1, 0.0, 0.25, 1.0)))
        .child(ink(what, SMALL, l.ink3))
}

fn bottom_bar(u: &Ui, l: &Look, cramped: bool) -> El {
    let n = u.n();
    let a = u.call.answered_count();
    let live = u.call.live();
    let mut dots = row().gap(4.0).center_y();
    for i in (0..n).filter(|_| n > 1 && !cramped) {
        let done = u.call.answered(i);
        dots = dots.child(el().key(format!("dot-{i}")).h(4.0).w(16.0).radius(2.0)
            .fill(if done { l.green } else { l.ink.alpha(0.14) }).motion(look::POP));
    }
    let flagged = (0..n).filter(|&i| u.call.q[i].flagged && !u.call.q[i].reason.trim().is_empty()).count();
    let status = if !live {
        "Nothing was sent".into()
    } else if flagged > 0 {
        format!("{flagged} question{} to send back", if flagged == 1 { "" } else { "s" })
    } else if a == 0 {
        "Nothing answered yet".into()
    } else if n == 1 { format!("Answer: {}", look::bare(&u.call.answer_text(0))) } else if cramped { format!("{a}/{n}") } else { format!("{a} of {n} answered") };
    let skip = if flagged > 0 {
        let qs: Vec<String> = (0..n).filter(|&i| u.call.q[i].flagged && !u.call.q[i].reason.trim().is_empty()).map(|i| format!("Q{}", i + 1)).collect();
        let open = (0..n).filter(|&i| !u.call.answered(i) && !u.call.q[i].flagged).count();
        format!("The agent will ask {} again{}", qs.join(", "), if open > 0 { format!(" · {open} unanswered skipped") } else { String::new() })
    } else if live && a > 0 && a < n { format!("{} will be skipped", n - a) } else if live && a == 0 { "Pick an answer, or skip and let the agent decide".into() } else { String::new() };
    let mut r = row().key("bar-inner").w_full().max_w(880.0).px(if cramped { 20.0 } else { 36.0 }).gap(12.0).center_y()
        .child(dots)
        .child(col().grow(1.0).shrink().min_w(0.0).gap(1.0)
            .child(ink(status, look::ui(13.0, 560.0), l.ink).truncate())
            .child(if skip.is_empty() || cramped { el() } else { ink(skip, SMALL, l.ink3).truncate() }));
    if live {
        // One action in the bar: Submit, or Send back once a question carries a written reason (⌘↵ means that then).
        // The way into the send-back form itself is the header button.
        let back_first = u.call.send_back_response().is_some();
        let (label, icon_, kind) = if back_first { ("Send back", &look::UNDO, Kind::Primary) }
            else if a == 0 { (if n > 1 { "Skip all" } else { "Skip" }, &look::SEND, Kind::Quiet) } else { ("Submit", &look::SEND, Kind::Primary) };
        let go = button("submit".into(), label, if a == 0 && !back_first { None } else { Some(icon_) }, kind, l)
            .on_press_tx(|s: &mut Huddle, tx: &mut Tx| s.finish(false, tx))
            .child(ink("⌘↵", look::ui(11.5, 600.0), if kind == Kind::Primary { l.on_accent.alpha(0.7) } else { l.ink3 }));
        r = r.child(go);
    }
    // The bar's contents line up with the sheet's content column.
    row().key("bar").absolute(0.0, 0.0).pin(Some(0.0), None, Some(0.0), Some(0.0)).h(68.0).justify_center().center_y()
        .backdrop_blur(14.0).fill(l.card.alpha(0.88)).border_sides([1.0, 0.0, 0.0, 0.0], l.line_soft)
        .child(r)
}

// ---------- discussion ----------

fn chat(s: &Huddle, u: &Ui, l: &Look, k: &Kit, layer: &mut Vec<El>, width: f32) -> El {
    let id = u.id;
    let qi = u.qi;
    let th = &u.call.threads[qi];
    let busy_now = u.call.agent_busy();
    let mut msgs = col().key(format!("msgs-{id}-{qi}")).w_full().gap(14.0).px(16.0).py(14.0);
    if th.is_empty() {
        msgs = msgs.child(empty_chat(u, l));
    }
    for (i, m) in th.iter().enumerate() {
        msgs = msgs.child(bubble(id, qi, i, m, u, l, k));
    }
    let tkey = format!("thread-{id}-{qi}");
    // The thread follows its bottom while you are there; scroll up to read and it holds still, offering a way back.
    let scroller = col().key(tkey.clone()).w_full().h_full().min_h(0.0).scroll(ScrollSpec { stick_bottom: true }).scroll_edge_fade(16.0)
        .on_at_bottom(|s: &mut Huddle, at| s.thread_away = !at).child(msgs);
    let mut thread = col().key(format!("thread-box-{id}-{qi}")).w_full().grow(1.0).min_h(0.0).child(scroller);
    if s.thread_away && !th.is_empty() {
        let k2 = tkey.clone();
        thread = thread.child(row().key("jump-latest").absolute(0.0, 0.0).pin(Some(0.0), None, Some(0.0), Some(10.0)).justify_center()
            .transition(Transition::offset(0.0, 8.0).combined(Transition::opacity())).motion(look::POP)
            .child(row().key("jump-pill").h(30.0).px(12.0).gap(6.0).center_y().radius(15.0).fill(l.ink).cursor(Cursor::Pointer)
                .role("button").label("Jump to latest").press_scale(0.95).shadow(4.0, 14.0, l.shadow)
                .on_press_tx(move |_: &mut Huddle, tx: &mut Tx| tx.scroll_to_bottom(k2.clone()))
                .child(icon(&look::CHEVRON, 12.0).color(l.card).rotate(std::f32::consts::FRAC_PI_2))
                .child(ink(if busy_now { "New replies" } else { "Jump to latest" }, look::ui(12.0, 600.0), l.card))));
    }

    let send: El = if busy_now {
        row().key("stop").size(30.0, 30.0).radius(9.0).center().fill(l.ink).cursor(Cursor::Pointer).role("button").label("Stop")
            .press_scale(0.92).on_press(move |s: &mut Huddle| if let Some(u) = s.ui_mut(id) { u.call.stop_chat(); })
            .child(icon(&look::STOP, 14.0).color(l.card))
    } else {
        let empty = u.chat[qi].text.trim().is_empty();
        row().key("send").size(30.0, 30.0).radius(9.0).center().fill(if empty { l.line } else { l.accent }).cursor(Cursor::Pointer)
            .role("button").label("Send").press_scale(0.92)
            .on_press_tx(move |s: &mut Huddle, tx: &mut Tx| s.send_chat(id, qi, tx))
            .child(icon(&look::SEND, 15.0).color(if empty { l.ink3 } else { l.on_accent }))
    };
    let input = TextArea::new(&u.chat[qi]).label("Message to the assistant").placeholder(format!("Ask about {}…", u.call.header(qi))).width(None).auto_grow(1, 6).reveal_caret_on_focus(true).plain()
        .trailing(send)
        .on_edit(move |s: &mut Huddle| s.field(id, Field::Chat, qi))
        .on_submit(move |s: &mut Huddle, tx: &mut Tx| s.send_chat(id, qi, tx))
        .on_key(move |s: &mut Huddle, e: &rune::KeyEvent, tx: &mut Tx| {
            if e.key == rune::Key::Enter && !e.mods.shift && !e.mods.cmd && !e.mods.alt { s.send_chat(id, qi, tx); return true; }
            cmd_enter(s, e, tx)
        })
        .build(k).key(format!("field-chat-{id}-{qi}"));
    let composer = col().key("composer").mx(12.0).mb(12.0).padding(4.0).radius(14.0).fill(l.card).border(1.0, l.line)
        .shadow(2.0, 10.0, l.shadow).child(input);
    // Quick replies once a conversation has started (the empty state offers its own).
    let mut quick = row().key("quick").w_full().px(12.0).pb(8.0).gap(6.0).flex_wrap();
    if !th.is_empty() && !busy_now && !th.last().is_some_and(|m| m.live) && u.call.live() {
        let mut q: Vec<(&str, &str)> = vec![("What would you pick?", "What would you pick, and why?"), ("Explain the options", "Explain each option in one or two lines.")];
        if u.call.can_draft(qi) { q.push(("Draft a note", "")); }
        for (label, prompt) in q {
            let c = row().key(format!("quick-{label}")).h(26.0).px(10.0).center_y().radius(13.0).border(1.0, l.line).cursor(Cursor::Pointer)
                .role("button").label(label).hover(l.ink.alpha(0.04)).press_scale(0.95)
                .transition(Transition::scale(0.9).combined(Transition::opacity())).motion(look::POP)
                .child(ink(label, look::ui(11.5, 560.0), l.ink2));
            quick = quick.child(if prompt.is_empty() {
                c.on_press_tx(move |s: &mut Huddle, tx: &mut Tx| { s.draft_note(id, qi); tx.scroll_into_view("drawer-note"); })
            } else {
                c.on_press_tx(move |s: &mut Huddle, tx: &mut Tx| { if let Some(u) = s.ui_mut(id) { u.chat[qi].replace_text(prompt); } s.send_chat(id, qi, tx); })
            });
        }
    }

    let header = row().key("chat-head").w_full().h(44.0).px(14.0).gap(8.0).center_y()
        .child(col().grow(1.0).shrink().min_w(0.0)
            .child(ink("Discuss", look::ui(13.5, 620.0), l.ink))
            .child(ink(format!("Q{} · {}", qi + 1, u.call.header(qi)), SMALL, l.ink3).truncate()))
        .child(if th.is_empty() { el() } else {
            row().key("copy-thread").size(26.0, 26.0).radius(7.0).center().cursor(Cursor::Pointer).role("button").label("Copy conversation")
                .hover(l.ink.alpha(0.06)).press_scale(0.9).help("Copy conversation")
                .on_press_tx(move |s: &mut Huddle, tx: &mut Tx| if let Some(u) = s.ui_mut(id) { tx.copy(thread_text(u, qi)); s.say("Conversation copied", "", true); })
                .child(icon(&look::COPY, 13.0).color(l.ink3))
        })
        .child(model_picker(s, l, layer));
    col().key("chat").w(width).h_full().pb(0.0).mr(12.0).mb(12.0).radius(18.0).fill(l.rail).border(1.0, l.line_soft).clip_rounded(18.0)
        .transition(Transition::offset(24.0, 0.0).combined(Transition::opacity())).motion(look::GLIDE)
        .child(header).child(thread).child(quick).child(composer)
}

/// The thread as plain text, for the clipboard.
fn thread_text(u: &Ui, qi: usize) -> String {
    let mut out = format!("{}\n\n", u.call.request.questions[qi].question);
    for m in &u.call.threads[qi] { out += &format!("{}: {}\n\n", if m.mine { "Me" } else { "Assistant" }, m.text.trim()); }
    out
}

fn empty_chat(u: &Ui, l: &Look) -> El {
    let id = u.id;
    let qi = u.qi;
    let mut c = col().key("chat-empty").w_full().gap(10.0).pt(18.0)
        .child(row().size(36.0, 36.0).radius(18.0).center().fill(l.accent_soft).mb(4.0).child(icon(&look::SPARK, 16.0).color(l.accent_ink)))
        .child(ink("Talk it through before you answer.", look::ui(15.0, 620.0), l.ink).wrap())
        .child(ink("The assistant has read the agent's conversation. Ask what the options mean, what it would pick, or what was already tried.", BODY, l.ink2).wrap())
        .child(ink("Type below, or start with one of these.", SMALL, l.ink3).mt(4.0));
    for p in ["Which option do you recommend?", "What are the trade-offs?", "What did the agent already try?"] {
        c = c.child(row().key(format!("prompt-{p}")).px(12.0).py(8.0).radius(10.0).border(1.0, l.line).cursor(Cursor::Pointer)
            .hover(l.ink.alpha(0.04)).press_scale(0.98).role("button").label(p)
            .on_press_tx(move |s: &mut Huddle, tx: &mut Tx| { if let Some(u) = s.ui_mut(id) { u.chat[qi].replace_text(p); } s.send_chat(id, qi, tx); })
            .child(ink(p, look::ui(12.5, 520.0), l.ink2)));
    }
    c
}

fn bubble(id: u64, qi: usize, i: usize, m: &ChatMsg, u: &Ui, l: &Look, k: &Kit) -> El {
    let key = format!("m-{i}");
    if m.mine {
        return row().key(key).w_full().justify_end()
            .transition(Transition::offset(0.0, 10.0).combined(Transition::opacity())).motion(look::GLIDE)
            .child(col().max_w(290.0).px(12.0).py(8.0).radius(14.0).fill(l.ink.alpha(0.06))
                .child(ink(m.text.clone(), look::ui(13.0, 450.0), l.ink).wrap()));
    }
    let mut c = col().key(key).w_full().gap(8.0).transition(Transition::opacity()).motion(look::GLIDE);
    // A reply stopped by the user arrives with "(stopped)" appended and its PICK line unparsed.
    let stopped = !m.live && !m.failed && m.text.trim_end().ends_with("(stopped)");
    let counts: Vec<usize> = u.call.request.questions.iter().map(|q| q.options.len()).collect();
    let (body, late_pick) = if stopped {
        huddle_core::call::split_pick(m.text.trim_end().trim_end_matches("(stopped)").trim_end(), &counts)
    } else { (String::new(), None) };
    // A PICK line mid-stream is for the app, not the reader.
    let live_body: String = if m.live { m.shown().lines().filter(|l| !l.trim_start().starts_with("PICK:")).collect::<Vec<_>>().join("\n") } else { String::new() };
    let shown = if stopped { body.as_str() } else if m.live { live_body.as_str() } else { m.shown() };
    // A stop can cut a multi-select PICK mid-list, so only a single pick survives it.
    let pick = m.pick.clone().or(late_pick.filter(|p| !u.call.multi(p.q)));
    if m.failed {
        return c.child(row().gap(8.0).items_start().px(12.0).py(10.0).radius(12.0).fill(l.red.alpha(0.08))
            .child(col().grow(1.0).shrink().min_w(0.0).gap(4.0)
                .child(ink(m.text.clone(), look::ui(12.5, 500.0), l.red).wrap())
                .child(if m.text.to_lowercase().contains("model") { ink("Pick another model in the menu above, then Retry.", SMALL, l.ink2).wrap() } else { el() }))
            .child(if u.call.live() { chip(format!("retry-{i}"), "Retry", &look::RETRY, l).on_press(move |s: &mut Huddle| s.retry(id, qi)) } else { el() }));
    }
    if !shown.is_empty() {
        // While words arrive, a caret rides the end of the last line.
        let src = if m.live && m.tool.is_none() { format!("{shown}\u{258F}") } else { shown.to_string() };
        c = c.child(Markdown::new(src).streaming(m.live).reveal(0.18).scroll_wide(true).wrap_code(false).render(&md_style(l, k)));
    }
    if m.live {
        let what = m.tool.clone().map(|t| format!("{t}…")).unwrap_or_else(|| if shown.is_empty() { "Thinking…".into() } else { String::new() });
        if !what.is_empty() { c = c.child(busy(l, &what)); }
    }
    if !m.live && !m.failed && !shown.is_empty() {
        let text = shown.to_string();
        let copy = text.clone();
        let mut acts = row().key("msg-actions").gap(2.0).ml(-10.0)
            .child(chip(format!("copy-msg-{i}"), "Copy", &look::COPY, l)
                .on_press_tx(move |s: &mut Huddle, tx: &mut Tx| { tx.copy(copy.clone()); s.say("Copied", "", true); }));
        if u.call.live() {
            acts = acts.child(chip(format!("note-msg-{i}"), "Add to note", &look::NOTE, l)
                .on_press(move |s: &mut Huddle| s.add_to_note(id, qi, &text)));
        }
        c = c.child(acts);
    }
    if stopped {
        c = c.child(row().key("stopped").gap(6.0).center_y()
            .child(icon(&look::STOP, 11.0).color(l.ink3)).child(ink("Stopped", SMALL, l.ink3)));
    }
    if let Some(p) = pick {
        let q = &u.call.request.questions[p.q];
        let names: Vec<String> = p.options.iter().filter_map(|&o| q.options.get(o).map(|x| look::bare(&x.label))).collect();
        let applied = p.options.iter().all(|o| u.call.q[p.q].picked.contains(o)) && (u.call.multi(p.q) || u.call.q[p.q].picked.len() == 1);
        let label = if applied { "Applied".to_string() } else { "Apply suggestion".to_string() };
        let mut b = row().key("apply").gap(10.0).px(12.0).py(10.0).radius(12.0).items_center()
            .fill(if applied { l.green.alpha(0.10) } else { l.accent_soft }).border(1.0, if applied { l.green.alpha(0.4) } else { l.accent.alpha(0.45) })
            .transition(Transition::scale(0.94).combined(Transition::opacity())).motion(look::POP)
            .child(icon(if applied { &look::CHECK } else { &look::SPARK }, 14.0).color(if applied { l.green } else { l.accent_ink }))
            .child(col().grow(1.0).shrink().min_w(0.0)
                .child(ink(label, look::ui(12.5, 620.0), if applied { l.green } else { l.accent_ink }))
                .child(ink(format!("Q{}: {}", p.q + 1, names.join(", ")), SMALL, l.ink2).wrap()));
        if !applied && u.call.live() {
            b = b.cursor(Cursor::Pointer).role("button").label("Apply suggestion").press_scale(0.97).hover(l.accent.alpha(0.06))
                .on_press(move |s: &mut Huddle| s.apply(id, p.clone()));
        }
        c = c.child(b);
    }
    c
}

fn theme_menu(s: &Huddle, l: &Look) -> El {
    let (all, notes) = look::themes();
    let mut menu = col().key("theme-menu").w(240.0).padding(6.0).gap(2.0).radius(12.0).fill(l.card).border(1.0, l.line).shadow(8.0, 28.0, l.shadow)
        .anchored("theme-btn", rune::Side::Bottom, rune::Align::End, 6.0).transition(Transition::scale(0.96).combined(Transition::opacity())).motion(look::POP)
        .role("menu").modal(true, |s: &mut Huddle| s.theme_open = false);
    for (i, t) in all.iter().enumerate() {
        let on = s.prefs.theme.eq_ignore_ascii_case(&t.name);
        let tl = Look::from_theme(t).unwrap_or(*l);
        let swatch = row().key("swatch").size(30.0, 20.0).radius(6.0).fill(tl.bg).border(1.0, tl.line).center().gap(3.0)
            .child(el().size(8.0, 8.0).radius(4.0).fill(tl.accent)).child(el().size(8.0, 3.0).radius(1.5).fill(tl.ink));
        menu = menu.child(row().key(format!("theme-{i}")).w_full().px(10.0).py(7.0).gap(10.0).center_y().radius(8.0).cursor(Cursor::Pointer)
            .role("menuitemradio").label(t.name.clone()).checked(on).hover(l.ink.alpha(0.05)).fill(if on { l.accent_soft } else { Color::TRANSPARENT })
            .on_press(move |s: &mut Huddle| { s.set_theme_index(i); s.theme_open = false; })
            .child(swatch).child(ink(t.name.clone(), look::ui(12.5, 600.0), l.ink).grow(1.0))
            .child(if on { icon(&look::CHECK, 13.0).color(l.accent_ink) } else { el() }));
    }
    if !notes.is_empty() { menu = menu.child(ink(format!("{} theme file{} skipped, see the terminal", notes.len(), if notes.len() == 1 { "" } else { "s" }), SMALL, l.red).px(10.0).pt(6.0).wrap()); }
    menu.child(ink("Add JSON files to ~/.huddle/next-themes", SMALL, l.ink3).px(10.0).pt(6.0).wrap())
}

fn model_picker(s: &Huddle, l: &Look, layer: &mut Vec<El>) -> El {
    let trigger = row().key("model").h(26.0).px(9.0).gap(5.0).center_y().radius(7.0).border(1.0, l.line).cursor(Cursor::Pointer)
        .role("button").label("Assistant model").has_popup(rune::HasPopup::Menu).expanded(s.picker_open)
        .hover(l.ink.alpha(0.04)).press_scale(0.96)
        .on_press(|s: &mut Huddle| s.picker_open = !s.picker_open)
        .child(ink(model_label(&s.prefs.model), look::ui(11.5, 600.0), l.ink2))
        .child(ink("·", SMALL, l.ink3))
        .child(ink(s.prefs.effort.clone(), look::ui(11.5, 500.0), l.ink3));
    if s.picker_open {
        let mut menu = col().key("model-menu").w(250.0).padding(6.0).gap(2.0).radius(12.0).fill(l.card).border(1.0, l.line).shadow(8.0, 28.0, l.shadow)
            .anchored("model", rune::Side::Bottom, rune::Align::End, 6.0).transition(Transition::scale(0.96).combined(Transition::opacity())).motion(look::POP)
            .modal(true, |s: &mut Huddle| s.picker_open = false);
        for (m, name, desc) in MODELS.iter() {
            let on = s.prefs.model == *m;
            menu = menu.child(row().key(format!("mm-{m}")).w_full().px(10.0).py(8.0).gap(10.0).radius(8.0).cursor(Cursor::Pointer)
                .role("menuitemradio").label(*name).checked(on).hover(l.ink.alpha(0.05)).fill(if on { l.accent_soft } else { Color::TRANSPARENT })
                .on_press(move |s: &mut Huddle| { let e = s.prefs.effort.clone(); s.set_model(m, &e); s.picker_open = false; })
                .child(col().grow(1.0).child(ink(*name, look::ui(12.5, 600.0), l.ink)).child(ink(*desc, SMALL, l.ink3).wrap()))
                .child(if on { icon(&look::CHECK, 13.0).color(l.accent_ink) } else { el() }));
        }
        let mut eff = row().key("efforts").w_full().pt(6.0).gap(4.0);
        for e in efforts() {
            let on = s.prefs.effort == *e;
            eff = eff.child(row().key(format!("ef-{e}")).grow(1.0).h(26.0).center().radius(7.0).cursor(Cursor::Pointer)
                .role("radio").label(*e).checked(on).fill(if on { l.ink } else { l.sunk }).press_scale(0.95)
                .on_press(move |s: &mut Huddle| { let m = s.prefs.model.clone(); s.set_model(&m, e); s.picker_open = false; })
                .child(ink(*e, look::ui(11.5, 600.0), if on { l.card } else { l.ink2 })));
        }
        menu = menu.child(row().px(10.0).pt(6.0).child(ink("Effort", TINY, l.ink3))).child(eff);
        menu = menu.child(ink("Applies from your next message", SMALL, l.ink3).px(10.0).pt(6.0));
        layer.push(menu);
    }
    trigger
}

// ---------- idle ----------

fn idle(s: &Huddle, l: &Look) -> El {
    let mut mark = el().key("mark").size(96.0, 96.0).center();
    for (i, r) in [96.0f32, 68.0, 40.0].iter().enumerate() {
        mark = mark.child(el().key(format!("ring-{i}")).absolute((96.0 - r) / 2.0, (96.0 - r) / 2.0).size(*r, *r).radius(r / 2.0)
            .border(1.2, l.accent.alpha(0.18 + 0.14 * i as f32))
            .looping(LoopSpec::opacity(3.2, i as f64 * 0.5, 0.35, 1.0)));
    }
    // The next call's sheet grows out of this dot when it lands.
    mark = mark.child(el().key("core").absolute(38.0, 38.0).size(20.0, 20.0).radius(10.0).fill(l.accent).shadow(2.0, 14.0, l.accent.alpha(0.45))
        .matched(format!("call-{}", s.next_id).as_str()).matched_motion(look::FLIGHT));
    let where_ = if let Some(e) = &s.listen_err { ink(e.clone(), SMALL, l.red).wrap() }
                 else if s.mode == crate::state::Mode::Demo {
                     let cmd = format!("huddle-send --socket {} 0", s.socket);
                     let copy = cmd.clone();
                     row().key("try-cmd").px(10.0).py(6.0).gap(8.0).radius(8.0).fill(l.sunk).border(1.0, l.line_soft).cursor(Cursor::Pointer)
                         .role("button").label("Copy the huddle-send command").hover(l.ink.alpha(0.04)).press_scale(0.97)
                         .on_press_tx(move |s: &mut Huddle, tx: &mut Tx| { tx.copy(copy.clone()); s.say("Command copied", "", true); })
                         .child(ink(home_tilde(&cmd), look::mono(11.0), l.ink2).max_w(440.0).truncate_middle())
                         .child(icon(&look::COPY, 12.0).color(l.ink3))
                 }
                 else { row().px(8.0).py(3.0).radius(6.0).child(ink(home_tilde(&s.socket), look::mono(11.0), l.ink3)) };
    if let Some(msg) = &s.live_blocked {
        // --live could not take the socket: say so in the window, with a way to try again once the other app is gone.
        let c = col().key("idle").w_full().max_w(480.0).gap(14.0).items_center()
            .child(row().size(56.0, 56.0).radius(28.0).center().fill(l.red.alpha(0.10)).mb(4.0).child(icon(&look::CLOSE, 24.0).color(l.red)))
            .child(ink("Not listening yet", look::ui(22.0, 600.0).tracking(-0.3), l.ink))
            .child(ink(msg.clone(), BODY, l.ink2).wrap())
            .child(row().gap(8.0).mt(6.0)
                .child(button("live-retry".into(), "Retry", Some(&look::RETRY), Kind::Primary, l).on_press(|s: &mut Huddle| s.retry_listen()))
                .child(button("live-quit".into(), "Quit", None, Kind::Quiet, l).on_press_tx(|_: &mut Huddle, tx: &mut Tx| tx.quit())));
        return col().key("idle-wrap").w_full().grow(1.0).center().px(24.0).child(c);
    }
    let mut c = col().key("idle").w_full().max_w(520.0).gap(14.0).items_center()
        .child(mark.mb(8.0))
        .child(ink("Listening", look::ui(22.0, 600.0).tracking(-0.3), l.ink))
        .child(ink(if s.mode == crate::state::Mode::Live { "Questions from your Claude Code sessions land here." }
                   else { "Demo mode: send a question with huddle-send to see it land." }, BODY, l.ink2))
        .child(where_);
    if !s.sent.is_empty() {
        let mut list = col().key("recent").w_full().mt(28.0).gap(2.0).child(ink("Recent", TINY, l.ink3).px(12.0).pb(6.0));
        for x in s.sent.iter().take(6) { list = list.child(sent_row(s, x, l, false)); }
        c = c.child(list);
    }
    // Presence plays on a mounting subtree's root. Listening shows once a folding sheet has cleared it,
    // and leaves before an arriving one grows.
    col().key("idle-wrap").w_full().grow(1.0).center().px(24.0)
        .transition(Transition::scale(0.98).combined(Transition::opacity()))
        .transition_motion(rune::Curve::tween(0.45, rune::Easing::EASE_IN), rune::Curve::tween(0.08, rune::Easing::EASE_OUT))
        .child(c)
}

/// One answered call; click to unfold what was sent for each question.
fn sent_row(s: &Huddle, x: &crate::state::Sent, l: &Look, compact: bool) -> El {
    let (ic, tint): (&'static Icon, Color) = match x.outcome {
        Outcome::Answered => (&look::CHECK, l.green), Outcome::SentBack => (&look::UNDO, l.amber), _ => (&look::CLOSE, l.red),
    };
    let id = x.id;
    let open = s.open_sent == Some(id) && !x.lines.is_empty();
    let mut head = row().w_full().gap(if compact { 8.0 } else { 12.0 }).center_y()
        .child(row().size(if compact { 18.0 } else { 22.0 }, if compact { 18.0 } else { 22.0 }).radius(11.0).center().fill(tint.alpha(0.14))
            .child(icon(ic, if compact { 10.0 } else { 12.0 }).color(tint)))
        .child(col().grow(1.0).shrink().min_w(0.0)
            .child(ink(x.title.clone(), look::ui(if compact { 12.5 } else { 13.0 }, 560.0), l.ink).truncate().help(x.repo.clone()))
            .child(if compact || open { el() } else { ink(x.summary.clone(), SMALL, l.ink3).truncate() }))
        .child(ink(ago(x.at), SMALL, l.ink3));
    // Every row keeps the chevron's slot, so the times share one right edge.
    head = head.child(if x.lines.is_empty() { el().size(12.0, 12.0) } else {
        icon(&look::CHEVRON, 12.0).color(l.ink3).rotate(if open { std::f32::consts::FRAC_PI_2 } else { 0.0 }).motion(look::POP) });
    let mut r = col().key(format!("sent-{id}")).w_full().px(if compact { 8.0 } else { 12.0 }).py(if compact { 7.0 } else { 9.0 }).gap(10.0).radius(10.0)
        .fill(if open { l.card } else { Color::TRANSPARENT })
        .transition(Transition::offset(0.0, -8.0).combined(Transition::opacity())).motion(look::GLIDE)
        .child(head);
    if !x.lines.is_empty() {
        r = r.cursor(Cursor::Pointer).role("button").label(format!("{}, sent {}", x.title, ago(x.at))).expanded(open)
            .hover(l.ink.alpha(0.035)).on_press(move |s: &mut Huddle| s.open_sent = if s.open_sent == Some(id) { None } else { Some(id) });
    }
    if open {
        let mut detail = col().key("detail").w_full().gap(10.0).pl(if compact { 26.0 } else { 34.0 }).pb(4.0)
            .transition(Transition::offset(0.0, -6.0).combined(Transition::opacity())).motion(look::GLIDE);
        for (h, a, note) in &x.lines {
            let mut line = col().gap(2.0).child(ink(h.clone(), TINY, l.ink3)).child(ink(a.clone(), look::ui(13.0, 520.0), l.ink).wrap());
            if !note.is_empty() { line = line.child(row().gap(6.0).items_start().child(icon(&look::NOTE, 11.0).color(l.ink3).mt(3.0)).child(ink(note.clone(), SMALL, l.ink2).wrap())); }
            detail = detail.child(line);
        }
        let text = x.lines.iter().map(|(h, a, n)| if n.is_empty() { format!("{h}: {a}") } else { format!("{h}: {a}\n  Note: {n}") }).collect::<Vec<_>>().join("\n");
        detail = detail.child(row().ml(-10.0).child(chip(format!("copy-sent-{id}"), "Copy what was sent", &look::COPY, l)
            .on_press_tx(move |s: &mut Huddle, tx: &mut Tx| { tx.copy(text.clone()); s.say("Copied", "", true); })));
        r = r.child(detail);
    }
    r
}

// ---------- toast ----------

fn toast(s: &Huddle, t: &crate::state::Toast, l: &Look) -> El {
    let (bg, fg) = (l.ink, l.card);
    let mut pill = row().key(format!("toast-{}", t.id)).h(48.0).pl(10.0).pr(if t.undo { 6.0 } else { 18.0 }).gap(10.0).center_y().radius(24.0)
        .role("status").live_region(rune::LiveRegion::Polite)
        .child(el().key("toast-surface").matched(format!("call-{}", t.id).as_str()).matched_in_place().matched_motion(look::FLIGHT)
            .absolute(0.0, 0.0).w_full().h_full().radius(24.0).fill(bg).shadow(10.0, 30.0, l.shadow).shadow(1.0, 3.0, l.shadow));
    pill = if t.undo {
        let left = s.pending.as_ref().map_or(0.0, |p| ((p.at - s.clock) / crate::state::GRACE).clamp(0.0, 1.0) as f32);
        pill.child(col().key("grace").size(28.0, 28.0).center()
                .child(ring(left, l.accent, fg.alpha(0.18), 26.0)))
            .child(ink(t.text.clone(), look::ui(13.5, 650.0), fg))
            .child(ink(t.detail.clone(), look::ui(12.5, 450.0), fg.alpha(0.7)).max_w(300.0).truncate())
            .child(row().key("undo").h(36.0).px(12.0).gap(6.0).center_y().radius(18.0).fill(fg.alpha(0.12)).cursor(Cursor::Pointer)
                .role("button").label("Undo").hover(fg.alpha(0.2)).press_scale(0.94)
                .on_press_tx(|s: &mut Huddle, tx: &mut Tx| s.undo(tx))
                .child(icon(&look::UNDO, 13.0).color(fg))
                .child(ink("Undo", look::ui(12.5, 620.0), fg))
                .child(ink("⌘Z", look::ui(11.0, 600.0), fg.alpha(0.55))))
    } else {
        pill.child(row().key("toast-mark").size(28.0, 28.0).radius(14.0).center().fill(if t.good { l.green } else { l.amber })
                .motion(look::POP).transition(Transition::scale(0.2))
                .child(icon(if t.good { &look::CHECK } else { &look::CLOSE }, 15.0).color(bg)))
            .child(ink(t.text.clone(), look::ui(13.5, 650.0), fg))
            .child(if t.detail.is_empty() { el() } else { ink(t.detail.clone(), look::ui(12.5, 450.0), fg.alpha(0.7)).max_w(360.0).truncate() })
    };
    // The pill's words arrive as its surface lands, and a replaced pill leaves quickly.
    row().key("toast-row").absolute(0.0, 0.0).pin(Some(0.0), None, Some(0.0), Some(84.0)).justify_center()
        .transition(Transition::offset(0.0, 12.0).combined(Transition::opacity()))
        .transition_motion(rune::Curve::tween(0.28, rune::Easing::EASE_IN), rune::Curve::tween(0.1, rune::Easing::EASE_OUT))
        .child(pill)
}

/// The send-back form: one modal sheet for the whole call. Every question shows its header and your answer
/// (if any) with a reason box; the ones with a reason go back to the agent, the answered rest are kept.
fn back_form(u: &Ui, l: &Look, k: &Kit, win_h: f32) -> El {
    let id = u.id;
    let n = u.n();
    let back: usize = (0..n).filter(|&i| !u.reason[i].text.trim().is_empty()).count();
    let kept = (0..n).filter(|&i| u.reason[i].text.trim().is_empty() && u.call.answered(i)).count();
    let mut list = col().key("back-list").w_full().gap(10.0);
    for i in 0..n {
        let ans = look::bare(&u.call.answer_text(i));
        let has = !u.reason[i].text.trim().is_empty();
        let can = u.call.can_draft(i);
        let drafting = u.call.q[i].drafting;
        let mut head = row().w_full().gap(8.0).center_y()
            .child(row().h(18.0).px(6.0).radius(9.0).center().fill(l.ink.alpha(0.06)).child(ink(format!("Q{}", i + 1), look::nums(10.5, 650.0), l.ink3)))
            .child(ink(u.call.header(i), look::ui(13.0, 620.0), l.ink).grow(1.0).shrink().truncate());
        head = head.child(if ans.is_empty() { ink("No answer yet", SMALL, l.ink3) } else {
            row().gap(5.0).center_y().shrink().child(icon(&look::CHECK, 11.0).color(l.green)).child(ink(ans.clone(), SMALL, l.ink2).max_w(220.0).truncate()) });
        let mut hint = row().gap(6.0).center_y()
            .child(ink(if has { "Goes back to the agent to be asked again." } else if ans.is_empty() { "Left unanswered: it is skipped unless you write a reason." } else { "Your answer is kept." }, SMALL, if has { l.amber } else { l.ink3 }).grow(1.0).shrink().wrap());
        if drafting { hint = hint.child(busy(l, "Drafting")); }
        else if can { hint = hint.child(chip(format!("draft-reason-{id}-{i}"), "Draft from discussion", &look::SPARK, l).on_press(move |s: &mut Huddle| s.draft_reason(id, i))); }
        list = list.child(col().key(format!("back-q-{i}")).w_full().gap(8.0).padding(12.0).radius(12.0).fill(l.sunk).border(1.0, if has { l.amber.alpha(0.55) } else { l.line_soft })
            .child(head)
            .child(ink(u.call.request.questions[i].question.clone(), BODY, l.ink2).wrap().max_lines(2))
            .child(TextArea::new(&u.reason[i]).label(format!("Why send {} back", u.call.header(i))).placeholder("What is wrong with this question, or what should the agent ask instead?")
                .width(None).auto_grow(2, 5).reveal_caret_on_focus(true)
                .on_edit(move |s: &mut Huddle| s.field(id, Field::Reason, i))
                .on_change(move |s: &mut Huddle, _: &mut Tx| s.synced(id, Field::Reason, i)).on_key(cmd_enter)
                .build(k).key(format!("field-reason-{id}-{i}")))
            .child(hint));
    }
    let status = if back == 0 { "Write a reason for at least one question".to_string() } else {
        format!("{back} question{} go{} back{}", if back == 1 { "" } else { "s" }, if back == 1 { "es" } else { "" }, if kept > 0 { format!(" · {kept} answer{} kept", if kept == 1 { "" } else { "s" }) } else { String::new() }) };
    let send = button("back-send".into(), "Send back", Some(&look::UNDO), if back == 0 { Kind::Quiet } else { Kind::Primary }, l)
        .on_press_tx(|s: &mut Huddle, tx: &mut Tx| s.finish(true, tx))
        .child(ink("⌘↵", look::ui(11.5, 600.0), if back == 0 { l.ink3 } else { l.on_accent.alpha(0.7) }));
    let card = col().key("back-card").w_full().max_w(600.0).mx(24.0).my(24.0).radius(20.0).fill(l.card).border(1.0, l.line)
        .shadow(18.0, 48.0, l.shadow).clip_rounded(20.0)
        .transition(Transition::scale(0.95).combined(Transition::opacity())).motion(look::POP)
        .role("dialog").label("Send back to the agent")
        .child(col().w_full().px(22.0).pt(20.0).pb(12.0).gap(4.0)
            .child(row().w_full().center_y()
                .child(ink("Send back to the agent", look::ui(17.0, 640.0), l.ink).grow(1.0))
                .child(row().key("back-close").size(26.0, 26.0).radius(7.0).center().cursor(Cursor::Pointer).role("button").label("Close")
                    .hover(l.ink.alpha(0.06)).on_press(|s: &mut Huddle| s.back_open = false).child(icon(&look::CLOSE, 13.0).color(l.ink3))))
            .child(ink("Write a reason under each question the agent should ask again. Questions you have answered and left alone are kept.", BODY, l.ink2).wrap()))
        .child(col().key("back-scroll").w_full().max_h((win_h - 250.0).clamp(160.0, 560.0)).px(22.0).pb(14.0).scroll(ScrollSpec::default()).scroll_edge_fade(14.0).child(list))
        .child(row().w_full().px(22.0).py(14.0).gap(10.0).center_y().border_sides([1.0, 0.0, 0.0, 0.0], l.line_soft)
            .child(ink(status, look::ui(12.5, 560.0), if back == 0 { l.ink3 } else { l.ink }).grow(1.0).shrink().wrap())
            .child(button("back-cancel".into(), "Cancel", None, Kind::Ghost, l).on_press(|s: &mut Huddle| s.back_open = false)
                .child(ink("Esc", look::ui(11.5, 600.0), l.ink3)))
            .child(send));
    el().key("back-scrim").absolute(0.0, 0.0).w_full().h_full().center().fill(l.ink.alpha(if l.dark { 0.45 } else { 0.28 }))
        .transition(Transition::opacity()).motion(look::GLIDE)
        .modal_tx(true, |s: &mut Huddle, tx: &mut Tx| { s.back_open = false; tx.blur(); })
        .child(card)
}

/// Asked before a quit that would drop waiting calls: the agents fall back to Claude Code's own dialog.
fn quit_sheet(s: &Huddle, l: &Look) -> El {
    let n = s.waiting();
    let card = col().key("quit-card").w(420.0).padding(24.0).gap(14.0).radius(20.0).fill(l.card).border(1.0, l.line).shadow(18.0, 48.0, l.shadow)
        .transition(Transition::scale(0.94).combined(Transition::opacity())).motion(look::POP)
        .role("alertdialog").label("Quit Huddle?")
        .child(ink(format!("{n} question{} still waiting", if n == 1 { " is" } else { "s are" }), look::ui(17.0, 640.0), l.ink))
        .child(ink("If you quit now, each agent falls back to Claude Code's own question dialog, so nothing is lost, but your picks here are.", BODY, l.ink2).wrap())
        .child(row().w_full().gap(8.0).justify_end().mt(6.0)
            .child(button("quit-keep".into(), "Keep open", None, Kind::Quiet, l).on_press(|s: &mut Huddle| s.quit_confirm = false))
            .child(button("quit-go".into(), "Quit anyway", None, Kind::Primary, l).on_press_tx(|_: &mut Huddle, tx: &mut Tx| tx.quit())));
    el().key("quit-scrim").absolute(0.0, 0.0).w_full().h_full().center().fill(l.ink.alpha(if l.dark { 0.45 } else { 0.28 }))
        .transition(Transition::opacity()).motion(look::GLIDE)
        .modal(true, |s: &mut Huddle| s.quit_confirm = false)
        .child(card)
}

/// The keyboard cheat sheet: frosted glass over the sheet, `?` to open, Esc to close.
fn help(l: &Look) -> El {
    let rows: &[(&str, &str)] = &[
        ("1 – 9", "Pick an option"), ("↑ ↓", "Move focus · Space picks"), ("← → Tab", "Previous / next question"),
        ("Space", "Pick, or clear the picked one"), ("⌫", "Clear this answer"), ("o", "Something else"), ("n", "Add a note"), ("/", "Jump to the discussion box"),
        ("⌘↵", "Submit"), ("⌘⇧↵", "Send back"), ("⌘Z", "Undo a send (5 s)"), ("⌘1 – ⌘9", "Jump to a call"), ("⌘[  ⌘]", "Previous / next call"), ("⌘F", "Filter the inbox (6+ calls)"), ("⌘⇧T", "Next theme"),
        ("Esc", "Leave a field, close a panel"), ("/note …", "In the discussion: draft a note"), ("?", "This sheet"),
    ];
    let mut grid = col().gap(2.0);
    for (k, what) in rows {
        grid = grid.child(row().h(30.0).gap(14.0).center_y()
            .child(row().w(96.0).justify_end().child(keycap(k, l)))
            .child(ink(*what, look::ui(13.0, 500.0), l.ink)));
    }
    let card = col().key("help-card").w(420.0).padding(24.0).gap(16.0).radius(20.0)
        .backdrop_blur(24.0).fill(l.card.alpha(0.80)).border(1.0, l.line).shadow(18.0, 48.0, l.shadow)
        .transition(Transition::scale(0.94).combined(Transition::opacity())).motion(look::POP)
        .role("dialog").label("Keyboard shortcuts")
        .child(row().center_y().child(ink("Keyboard", look::ui(16.0, 640.0), l.ink).grow(1.0))
            .child(ink("Bare keys rest while you type", SMALL, l.ink3)))
        .child(grid);
    el().key("help").absolute(0.0, 0.0).w_full().h_full().center().fill(l.ink.alpha(0.14))
        .transition(Transition::opacity()).motion(look::GLIDE)
        .modal(true, |s: &mut Huddle| s.help_open = false)
        .child(card)
}

/// The Dock icon: a paper squircle with the listening rings and the violet light.
fn app_icon() -> El {
    let l = Look::named(look::DEFAULT_THEME);
    rune::canvas_with(move |size, _| {
        let w = size[0];
        let m = w * 0.09;
        let side = w - 2.0 * m;
        let c = w / 2.0;
        let circle = |r: f32| -> Vec<[f32; 2]> {
            (0..=96).map(|i| { let a = i as f32 / 96.0 * std::f32::consts::TAU; [c + r * a.cos(), c + r * a.sin()] }).collect()
        };
        let mut sh = Shape::new().rounded_rect([m, m, side, side], side * 0.225, l.card);
        for (r, light) in [(0.34f32, 0.86f32), (0.25, 0.74), (0.16, 0.62)] {
            sh = sh.stroke(circle(side * r), (w * 0.018).max(1.0), rune::oklch(light, 0.09 + (0.86 - light) * 0.5, 285.0));
        }
        sh.fill(circle(side * 0.085), l.accent)
    }).w_full().h_full()
}

/// A path as shown: the home folder as "~".
fn home_tilde(p: &str) -> String {
    match std::env::var("HOME") { Ok(h) if !h.is_empty() => p.replace(&h, "~"), _ => p.to_string() }
}
