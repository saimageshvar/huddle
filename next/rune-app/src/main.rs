//! Huddle in Rune: answers Claude Code's AskUserQuestion calls arriving over a Unix socket.
//! `huddle-rune` (demo: private socket + fixtures), `--live` (the Swift hook's socket),
//! `--snap out.png --scene <name>` (headless renders).

mod look;
mod mac;
mod state;
mod view;

use huddle_core::{Prefs, ServerEvent, fixtures::demo_requests};
use rune::{App, AppSpec, MenuItem};
use state::{Huddle, Mode};

fn init() -> Huddle {
    let live = rune::extra_args().iter().any(|a| a == "--live") || std::env::args().any(|a| a == "--live");
    let mut prefs = Prefs::load();
    // `--look NAME` overrides the saved theme for this run (headless renders, screenshots).
    let args: Vec<String> = rune::extra_args().iter().cloned().chain(std::env::args()).collect();
    if let Some(n) = args.windows(2).find(|w| w[0] == "--look").map(|w| w[1].clone()) { prefs.theme = n; }
    let mut s = Huddle::new(if live { Mode::Live } else { Mode::Demo }, prefs);
    if !live {
        for r in demo_requests() { s.arrive(r, None); }
    }
    if rune::tooling::headless_run().is_none() { s.load_history(); }
    s
}

/// The menu bar: every action with its shortcut. Keys reach the window first (`keys_first`), so
/// text fields and the app's own key handling behave the same with or without the menus.
fn menus() -> Vec<MenuItem<Huddle>> {
    let key = |k: &str| k.parse::<rune::Shortcut>().expect("valid shortcut");
    let item = |title: &str, k: Option<&str>, menu: &str, f: fn(&mut Huddle, &mut rune::Tx)| {
        let mut m = MenuItem::new(title, f).menu(menu);
        if let Some(k) = k { m = m.key_equivalent(key(k)).keys_first(); }
        m
    };
    vec![
        item("Submit", Some("cmd+enter"), "Call", |s, tx| s.finish(false, tx)),
        item("Send Back…", Some("cmd+shift+enter"), "Call", |s, _| s.open_back(None)),
        item("Undo Send", Some("cmd+z"), "Call", |s, tx| s.undo(tx)),
        MenuItem::separator().menu("Call"),
        item("Previous Call", Some("cmd+bracketleft"), "Call", |s, _| s.step_call(-1)),
        item("Next Call", Some("cmd+bracketright"), "Call", |s, _| s.step_call(1)),
        item("Filter Inbox", Some("cmd+f"), "Call", |s, _| if s.calls.len() >= state::FILTER_FROM { s.filter.focused = true }),
        // Question items carry no key equivalent: their bare keys (← → n) must stay with text fields.
        MenuItem::separator().menu("Call"),
        item("Previous Question  ←", None, "Call", |s, _| s.go_q(-1)),
        item("Next Question  →", None, "Call", |s, _| s.go_q(1)),
        item("Clear Answer  ⌫", None, "Call", |s, _| if let Some(u) = s.cur().filter(|u| !u.review) { let (id, qi) = (u.id, u.qi); s.clear_answer(id, qi); }),
        item("Add a Note  n", None, "Call", |s, tx| {
            if let Some(u) = s.cur_mut().filter(|u| !u.review) { let qi = u.qi; u.drawer = state::Drawer::Note; u.note[qi].focused = true; tx.scroll_into_view("drawer-note"); }
        }),
        item("Paper Blue", None, "Theme", |s, _| s.set_named_theme("Paper Blue")),
        item("Paper Orange", None, "Theme", |s, _| s.set_named_theme("Paper Orange")),
        item("Dark", None, "Theme", |s, _| s.set_named_theme("Dark")),
        MenuItem::separator().menu("Theme"),
        item("Next Theme", Some("cmd+shift+t"), "Theme", |s, _| s.step_theme(1)),
        item("Previous Theme", None, "Theme", |s, _| s.step_theme(-1)),
        item("Focus Discussion", Some("cmd+slash"), "View", |s, _| s.focus_chat()),
        item("Keyboard Shortcuts", Some("shift+slash"), "View", |s, _| s.help_open = !s.help_open),
        item("Huddle Keyboard Shortcuts", None, "Help", |s, _| s.help_open = true),
    ]
}

/// Starts the socket server; every event is marshalled onto the app's loop.
pub fn listen_on(h: &rune::AppHandle<Huddle>, path: &std::path::Path) -> std::io::Result<()> {
    let sh = h.clone();
    huddle_core::listen(path, move |ev| match ev {
        ServerEvent::Arrived { id, request, reply } => sh.update(move |s, tx| { tx.animated(); s.arrive(request, Some((id, reply))); s.arrival_signal(tx); }),
        ServerEvent::Dropped { id } => sh.update(move |s, tx| { tx.animated(); s.dropped(id) }),
    })
}

pub fn blocked_message(e: &std::io::Error, path: &str) -> String {
    if e.kind() == std::io::ErrorKind::AddrInUse {
        format!("Another Huddle is already answering on {path}, most likely the Swift app. Quit it from its menu (Huddle > Quit), then press Retry.")
    } else {
        format!("Could not listen on {path}: {e}")
    }
}

static TERM: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
extern "C" fn on_term(_: libc::c_int) { TERM.store(true, std::sync::atomic::Ordering::SeqCst); }

/// SIGTERM, SIGINT and SIGHUP quit through the normal path (so the socket file goes and waiting calls are released)
/// instead of killing the process with the socket left behind.
fn watch_signals(h: &rune::AppHandle<Huddle>) {
    for sig in [libc::SIGTERM, libc::SIGINT, libc::SIGHUP] { unsafe { libc::signal(sig, on_term as *const () as usize); } }
    let h = h.clone();
    std::thread::spawn(move || loop {
        std::thread::sleep(std::time::Duration::from_millis(150));
        if TERM.swap(false, std::sync::atomic::Ordering::SeqCst) {
            h.update(|s, tx| { s.shutdown(); tx.quit(); });
        }
    });
}

fn main() {
    let spec = AppSpec::<Huddle> {
        scenes: state::SCENES,
        fonts: rune_theme_opencode::FONTS,
        families: rune_theme_opencode::FAMILIES,
        poll: Some(state::poll),
        on_key: Some(state::on_key),
        min_size: Some((720.0, 480.0)),
        ..AppSpec::new("Huddle", (1080.0, 720.0), init, view::view)
    };
    // Unsteered motion (idle breathing, streaming growth) paces at 24 Hz; input-driven springs keep full rate.
    let app = menus().into_iter().fold(App::new(spec).ambient_fps(24.0), App::menu_item)
        .on_quit_request(|s, _| if s.quit_gate() { rune::QuitResponse::Quit } else { rune::QuitResponse::Defer })
        .on_close_request(|s, _| if s.quit_gate() { rune::CloseResponse::Close } else { rune::CloseResponse::Defer })
        .on_window(|w| mac::remember_window(w)).on_open_url(|s, url, tx| s.open_url(url, tx)).on_quit(|s, _| s.shutdown());
    let h = app.handle();
    mac::connect(&h);
    if rune::tooling::headless_run().is_none() {
        std::thread::spawn(huddle_core::agent::reap_stale);
        let live = std::env::args().any(|a| a == "--live");
        let path = huddle_core::socket_path(live, "rune");
        let shown = path.display().to_string();
        let res = listen_on(&h, &path);
        if let Err(e) = &res { eprintln!("huddle-rune: {}", blocked_message(e, &shown)); }
        let (owned, err) = match res { Ok(()) => (Some(path), None), Err(e) => (None, Some(blocked_message(&e, &shown))) };
        // A taken live socket is explained in the window, with Retry; it is not only a line on stderr.
        h.update(move |s, _| {
            s.socket = shown;
            s.socket_owned = owned;
            if live { s.live_blocked = err } else { s.listen_err = err }
        });
        watch_signals(&h);
    }
    let hh = h.clone();
    h.update(move |s, _| s.handle = Some(hh));
    app.run();
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::look::Look;
    use huddle_core::{CallState, server};
    use rune::{Env, Key, KeyEvent, Mods};
    use std::sync::{Mutex, mpsc};

    fn rt() -> rune::Runtime<Huddle> { rt_sized((1080.0, 720.0)) }
    fn rt_sized(size: (f32, f32)) -> rune::Runtime<Huddle> {
        let spec = AppSpec::<Huddle> { on_key: Some(state::on_key), poll: Some(state::poll), ..AppSpec::new("Huddle", size, || Huddle::new(Mode::Demo, Prefs::default()), view::view) };
        let mut rt = App::new(spec).headless_runtime(size, Env::new(false, 1.0));
        rt.frame(0.0);
        rt
    }
    fn key(rt: &mut rune::Runtime<Huddle>, k: Key, mods: Mods) { rt.key(KeyEvent { key: k, mods }); rt.frame(1.0 / 60.0); }
    fn wait_grace(rt: &mut rune::Runtime<Huddle>) { for _ in 0..((state::GRACE + 0.5) * 60.0) as usize { rt.frame(1.0 / 60.0); } }

    #[test]
    fn socket_to_reply_by_keyboard_and_cancel() {
        let path = std::env::temp_dir().join(format!("hn-rune-{}.sock", std::process::id()));
        let (tx, rx) = mpsc::channel();
        let tx = Mutex::new(tx);
        server::listen(&path, move |e| { tx.lock().unwrap().send(e).unwrap(); }).unwrap();
        let mut rt = rt();

        // One question, two options: pick 2 by key, then ⌘↵.
        let req = demo_requests().remove(2);
        let p = path.clone();
        let client = std::thread::spawn(move || server::ask(&p, &req).unwrap());
        let ServerEvent::Arrived { id, request, reply } = rx.recv().unwrap() else { panic!() };
        rt.update(move |s, _| s.arrive(request, Some((id, reply))));
        rt.frame(0.0);
        key(&mut rt, Key::Text("2".into()), Mods::default());
        key(&mut rt, Key::Enter, Mods { cmd: true, ..Mods::default() });
        assert!(rt.state.pending.is_some(), "held for the grace period");
        key(&mut rt, Key::Command('z'), Mods { cmd: true, ..Mods::default() });
        assert!(rt.state.pending.is_none() && rt.state.calls.len() == 1, "⌘Z undoes the send");
        key(&mut rt, Key::Enter, Mods { cmd: true, ..Mods::default() });
        wait_grace(&mut rt);
        let r = client.join().unwrap().expect("a reply");
        assert_eq!(r.kind, "answer");
        let a = r.answers.unwrap();
        assert_eq!(a.values().next().unwrap(), "Maintenance window");
        assert!(rt.state.calls.is_empty() && rt.state.toast.is_some());

        // Mouse: click option 1 of the first question of call 0, a note, then submit.
        let req = demo_requests().remove(0);
        let p = path.clone();
        let client = std::thread::spawn(move || server::ask(&p, &req).unwrap());
        let ServerEvent::Arrived { id, request, reply } = rx.recv().unwrap() else { panic!() };
        rt.update(move |s, _| s.arrive(request, Some((id, reply))));
        for _ in 0..30 { rt.frame(1.0 / 60.0); }
        let (x, y) = rt.find("opt-0").unwrap();
        rt.pointer_down(x, y); rt.pointer_up(x, y); rt.frame(1.0 / 60.0);
        key(&mut rt, Key::Text("n".into()), Mods::default());
        assert!(rt.state.typing(), "n focuses the note");
        rt.key(KeyEvent { key: Key::Text("use okta".into()), mods: Mods::default() }); rt.frame(1.0 / 60.0);
        key(&mut rt, Key::Text("2".into()), Mods::default());
        assert_eq!(rt.state.calls[0].call.q[0].picked.len(), 1, "bare keys are dead while typing");
        key(&mut rt, Key::Escape, Mods::default());
        let (x, y) = rt.find("submit").unwrap();
        rt.pointer_down(x, y); rt.pointer_up(x, y); rt.frame(1.0 / 60.0);
        wait_grace(&mut rt);
        let r = client.join().unwrap().expect("a reply");
        let q0 = &demo_requests()[0].questions[0].question;
        assert_eq!(r.answers.as_ref().unwrap()[q0], "OIDC with PKCE (Recommended)");
        assert_eq!(r.annotations.as_ref().unwrap()[q0]["notes"], "use okta2");
        assert_eq!(r.answers.as_ref().unwrap()[&demo_requests()[0].questions[1].question], huddle_core::SKIPPED);

        // Cancel: the hook goes away mid-call.
        let mut s = std::os::unix::net::UnixStream::connect(&path).unwrap();
        use std::io::Write;
        let mut line = serde_json::to_vec(&demo_requests()[1]).unwrap();
        line.push(b'\n');
        s.write_all(&line).unwrap();
        let ServerEvent::Arrived { id, request, reply } = rx.recv().unwrap() else { panic!() };
        rt.update(move |s, _| s.arrive(request, Some((id, reply))));
        rt.frame(0.0);
        drop(s);
        let ServerEvent::Dropped { id: d } = rx.recv().unwrap() else { panic!() };
        rt.update(move |s, _| s.dropped(d));
        rt.frame(0.0);
        assert_eq!(rt.state.calls[0].call.state, CallState::Cancelled);
        assert!(rt.find("stopped").is_some(), "shows the agent stopped waiting");
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn send_back_is_a_form_that_needs_a_reason() {
        let mut rt = rt();
        let req = demo_requests().remove(2);
        rt.update(move |s, _| s.arrive(req, None));
        rt.frame(0.0);
        key(&mut rt, Key::Enter, Mods { cmd: true, shift: true, ..Mods::default() });
        for _ in 0..20 { rt.frame(1.0 / 60.0); }
        assert!(rt.state.back_open && rt.find("back-card").is_some(), "⌘⇧↵ opens the form");
        assert!(rt.state.typing(), "the caret is in the reason of the question on screen");
        key(&mut rt, Key::Enter, Mods { cmd: true, ..Mods::default() });
        assert!(rt.state.pending.is_none() && rt.state.back_open, "no reason yet: ⌘↵ in the form only explains");
        rt.key(KeyEvent { key: Key::Text("wrong table".into()), mods: Mods::default() }); rt.frame(1.0 / 60.0);
        assert!(rt.state.calls[0].call.q[0].flagged, "a written reason flags the question");
        key(&mut rt, Key::Enter, Mods { cmd: true, ..Mods::default() });
        assert!(!rt.state.back_open && rt.state.pending.as_ref().is_some_and(|p| p.back), "⌘↵ in the form sends it back");
        wait_grace(&mut rt);
        assert!(rt.state.calls.is_empty());
    }

    #[test]
    fn one_send_back_entry_sits_in_the_header_on_every_question_and_review() {
        for size in [(720.0, 560.0), (1280.0, 800.0)] {
            let mut rt = rt_sized(size);
            rt.update(|s, _| { s.calls.clear(); s.sel = None; s.arrive(demo_requests().remove(0), None); });
            for _ in 0..30 { rt.frame(1.0 / 60.0); }
            for step in 0..3 {
                let n = rt.elements().iter().filter(|e| e.key.as_deref().is_some_and(|k| k == "send-back" || k.starts_with("back-open"))).count();
                assert_eq!(n, 1, "{size:?} step {step}: exactly one send-back control");
                let [_, y, _, h] = rt.presented("send-back").unwrap().0;
                let [_, hy, _, hh] = rt.presented("head").unwrap().0;
                assert!(y >= hy && y + h <= hy + hh + 1.0, "it lives in the header");
                key(&mut rt, Key::Right, Mods::default());
                for _ in 0..30 { rt.frame(1.0 / 60.0); }
            }
            assert!(rt.state.calls[0].review || rt.state.calls[0].qi == 0);
            let (x, y) = rt.find("send-back").unwrap();
            rt.pointer_move(x, y); rt.pointer_down(x, y); rt.pointer_up(x, y);
            for _ in 0..20 { rt.frame(1.0 / 60.0); }
            assert!(rt.state.back_open, "the header button opens the form");
            key(&mut rt, Key::Escape, Mods::default());
            rt.update(|s, _| { s.calls[0].reason[0].replace_text("no"); s.synced(1, state::Field::Reason, 0); });
            for _ in 0..30 { rt.frame(1.0 / 60.0); }
            assert!(rt.find("submit").is_some() && rt.find("send-back").is_some(), "the bar keeps one action (it reads Send back now)");
        }
    }

    #[test]
    fn the_send_back_form_traps_esc_and_sends_a_mix() {
        let mut rt = rt();
        let req = demo_requests().remove(0);
        rt.update(move |s, _| s.arrive(req, None));
        rt.frame(0.0);
        key(&mut rt, Key::Text("1".into()), Mods::default());
        let (x, y) = rt.find("send-back").unwrap();
        rt.pointer_down(x, y); rt.pointer_up(x, y);
        for _ in 0..20 { rt.frame(1.0 / 60.0); }
        assert!(rt.state.back_open, "the Send back button opens the form");
        for q in 0..2 { assert!(rt.find(&format!("field-reason-1-{q}")).is_some(), "every question has a reason box"); }
        key(&mut rt, Key::Escape, Mods::default());
        assert!(!rt.state.back_open && rt.state.calls.len() == 1, "Esc closes it from inside a field");
        rt.update(|s, _| s.open_back(Some(1)));
        rt.frame(0.0);
        rt.key(KeyEvent { key: Key::Text("ask for the real constraint".into()), mods: Mods::default() }); rt.frame(1.0 / 60.0);
        key(&mut rt, Key::Text("2".into()), Mods::default());
        assert!(rt.state.calls[0].call.q[0].picked.len() == 1 && rt.state.calls[0].reason[1].text.ends_with('2'), "bare keys stay in the field");
        let r = rt.state.calls[0].call.send_back_response().unwrap().reason.unwrap();
        assert!(r.contains("ask for the real constraint") && r.contains("keep when you ask again"), "Q1 kept, Q2 sent back: {r}");
    }

    #[test]
    fn chat_streams_and_applies_the_suggestion() {
        unsafe { std::env::set_var("HUDDLE_FAKE_AGENT", "1") };
        let mut rt = rt();
        let req = demo_requests().remove(2);
        let (tx, rx) = mpsc::channel::<(u64, huddle_core::AgentEvent)>();
        let tx = Mutex::new(tx);
        rt.update(move |s, _| {
            s.arrive(req, None);
            s.calls[0].call.set_agent_sink(std::sync::Arc::new(move |r, e| { tx.lock().unwrap().send((r, e)).unwrap(); }));
        });
        rt.frame(0.0);
        key(&mut rt, Key::Text("/".into()), Mods::default());
        assert!(rt.state.typing());
        rt.key(KeyEvent { key: Key::Text("which?".into()), mods: Mods::default() }); rt.frame(1.0 / 60.0);
        key(&mut rt, Key::Enter, Mods::default());
        let id = rt.state.calls[0].id;
        let mut saw_tool = false;
        while let Ok((r, e)) = rx.recv_timeout(std::time::Duration::from_secs(10)) {
            let done = matches!(e, huddle_core::AgentEvent::Done);
            saw_tool |= matches!(e, huddle_core::AgentEvent::Tool(_));
            rt.update(move |s, tx| s.agent_event(id, r, e, tx));
            rt.frame(1.0 / 60.0);
            if done { break; }
        }
        assert!(saw_tool);
        let last = rt.state.calls[0].call.threads[0].last().unwrap().clone();
        assert!(!last.live && last.pick.is_some(), "reply finished with a PICK");
        for _ in 0..30 { rt.frame(1.0 / 60.0); }
        let (x, y) = rt.find("apply").expect("Apply suggestion button");
        rt.pointer_down(x, y); rt.pointer_up(x, y); rt.frame(1.0 / 60.0);
        assert!(rt.state.calls[0].call.q[0].picked.contains(&0));
        assert!(rt.find("suggested").is_some(), "the suggested option is tagged");
    }

    #[test]
    fn a_reply_finishing_during_the_grace_survives_undo() {
        unsafe { std::env::set_var("HUDDLE_FAKE_AGENT", "1") };
        let mut rt = rt();
        let req = demo_requests().remove(2);
        let (tx, rx) = mpsc::channel::<(u64, huddle_core::AgentEvent)>();
        let tx = Mutex::new(tx);
        rt.update(move |s, _| {
            s.arrive(req, None);
            s.calls[0].call.set_agent_sink(std::sync::Arc::new(move |r, e| { tx.lock().unwrap().send((r, e)).unwrap(); }));
        });
        let id = rt.state.calls[0].id;
        rt.update(move |s, tx| {
            s.pick_with(id, 0, 1, false, tx);
            s.calls[0].chat[0].replace_text("which?"); s.send_chat(id, 0, tx);
            s.calls[0].chat[0].replace_text("and?"); s.send_chat(id, 0, tx);
            s.finish(false, tx);
        });
        assert!(rt.state.pending.is_some());
        assert_eq!(rt.state.pending.as_ref().unwrap().ui.call.threads[0].len(), 2, "a second ask waits for the first reply");
        while let Ok((r, e)) = rx.recv_timeout(std::time::Duration::from_secs(10)) {
            let done = matches!(e, huddle_core::AgentEvent::Done);
            rt.update(move |s, tx| s.agent_event(id, r, e, tx));
            if done { break; }
        }
        rt.update(|s, tx| s.undo(tx));
        let last = rt.state.calls[0].call.threads[0].last().unwrap().clone();
        assert!(!last.live && last.pick.is_some(), "the reply landed while the send was held");
    }

    #[test]
    fn keys_live_again_after_a_drawer_closes_under_its_field() {
        let mut rt = rt();
        let req = demo_requests().remove(2);
        rt.update(move |s, _| s.arrive(req, None));
        rt.frame(0.0);
        key(&mut rt, Key::Text("n".into()), Mods::default());
        assert!(rt.state.typing(), "the note field has focus");
        rt.update(|s, _| s.calls[0].drawer = state::Drawer::None);
        key(&mut rt, Key::Text("2".into()), Mods::default());
        assert!(rt.state.calls[0].call.q[0].picked.contains(&1), "2 picks once the drawer is gone");
    }

    #[test]
    fn a_dock_menu_pick_opens_that_call() {
        let mut rt = rt();
        for r in demo_requests() { rt.update(move |s, _| s.arrive(r, None)); }
        let id = rt.state.calls[2].id;
        rt.update(move |s, tx| s.open_url(&format!("huddle-call:{id}"), tx));
        assert_eq!(rt.state.sel, Some(id));
        rt.update(|s, tx| s.open_url("huddle-call:999", tx));
        assert_eq!(rt.state.sel, Some(id), "an unknown call changes nothing");
    }

    #[test]
    fn a_written_send_back_reason_survives_submit() {
        let mut rt = rt();
        let req = demo_requests().remove(0);
        rt.update(move |s, _| s.arrive(req, None));
        rt.frame(0.0);
        key(&mut rt, Key::Enter, Mods { cmd: true, shift: true, ..Mods::default() });
        rt.key(KeyEvent { key: Key::Text("ask which IdPs".into()), mods: Mods::default() }); rt.frame(1.0 / 60.0);
        key(&mut rt, Key::Escape, Mods::default());
        assert!(!rt.state.back_open && !rt.state.typing());
        key(&mut rt, Key::Enter, Mods { cmd: true, ..Mods::default() });
        assert!(rt.state.pending.as_ref().is_some_and(|p| p.back), "⌘↵ sends it back rather than dropping the reason");
    }

    #[test]
    fn cmd_digits_count_the_filtered_rows() {
        let mut rt = rt();
        for _ in 0..2 { for r in demo_requests() { rt.update(move |s, _| s.arrive(r, None)); } }
        rt.update(|s, _| s.filter = rune::TextEdit::new("ledger"));
        key(&mut rt, Key::Command('2'), Mods { cmd: true, ..Mods::default() });
        let u = rt.state.cur().unwrap();
        assert!(u.call.session_name().contains("ledger") && u.id == rt.state.calls[5].id, "⌘2 is the second visible row");
    }

    /// Real `claude -p` behind the side chat: `cargo test -- --ignored real_claude`.
    #[test]
    #[ignore]
    fn real_claude_answers_with_a_pick() {
        unsafe { std::env::remove_var("HUDDLE_FAKE_AGENT") };
        let mut rt = rt();
        let req = demo_requests().remove(2);
        let (tx, rx) = mpsc::channel::<(u64, huddle_core::AgentEvent)>();
        let tx = Mutex::new(tx);
        rt.update(move |s, _| {
            s.arrive(req, None);
            s.calls[0].call.set_agent_sink(std::sync::Arc::new(move |r, e| { tx.lock().unwrap().send((r, e)).unwrap(); }));
        });
        let id = rt.state.calls[0].id;
        rt.update(move |s, tx| { s.calls[0].chat[0].replace_text("Which option is safest for a busy production table? One sentence."); s.send_chat(id, 0, tx); });
        while let Ok((r, e)) = rx.recv_timeout(std::time::Duration::from_secs(120)) {
            let done = matches!(e, huddle_core::AgentEvent::Done);
            rt.update(move |s, tx| s.agent_event(id, r, e, tx));
            if done { break; }
        }
        let last = rt.state.calls[0].call.threads[0].last().unwrap().clone();
        eprintln!("reply: {:?}\npick: {:?}", last.text, last.pick);
        assert!(!last.live && !last.failed && !last.shown().contains("PICK:"));
        assert!(!last.text.to_lowercase().contains("hap decision"), "user hooks must not leak into replies");
    }

    #[test]
    fn copying_a_sent_row_keeps_it_open() {
        let mut rt = rt();
        rt.update(|s, _| {
            s.sent.push(state::Sent { id: 7, title: "t".into(), repo: "r".into(), summary: "a".into(), outcome: state::Outcome::Answered,
                at: std::time::SystemTime::now(), lines: vec![("Q".into(), "A".into(), String::new())] });
            s.open_sent = Some(7);
        });
        for _ in 0..30 { rt.frame(1.0 / 60.0); }
        let (x, y) = rt.find("copy-sent-7").expect("copy chip");
        rt.pointer_down(x, y); rt.pointer_up(x, y); rt.frame(1.0 / 60.0);
        assert_eq!(rt.state.open_sent, Some(7), "the chip's press doesn't fold the row");
        assert!(rt.state.toast.as_ref().is_some_and(|t| t.text == "Copied"));
    }

    #[test]
    fn arrows_walk_questions_then_review() {
        let mut rt = rt();
        let req = demo_requests().remove(0);
        rt.update(move |s, _| s.arrive(req, None));
        rt.frame(0.0);
        key(&mut rt, Key::Right, Mods::default());
        assert_eq!(rt.state.calls[0].qi, 1);
        key(&mut rt, Key::Right, Mods::default());
        assert!(rt.state.calls[0].review && rt.find("rv-0").is_some(), "after the last question comes the review page");
        key(&mut rt, Key::Text("2".into()), Mods::default());
        assert!(rt.state.calls[0].call.q.iter().all(|q| q.picked.is_empty()), "a digit on the review page picks nothing");
        assert!(!rt.state.calls[0].review && rt.state.calls[0].qi == 1, "it opens that question");
        key(&mut rt, Key::Right, Mods::default());
        key(&mut rt, Key::Right, Mods::default());
        assert!(!rt.state.calls[0].review && rt.state.calls[0].qi == 0, "past review wraps to Q1");
        key(&mut rt, Key::Text("1".into()), Mods::default());
        key(&mut rt, Key::Right, Mods::default());
        key(&mut rt, Key::Text("1".into()), Mods::default());
        key(&mut rt, Key::Right, Mods::default());
        assert!(rt.state.calls[0].review);
        key(&mut rt, Key::Enter, Mods::default());
        assert!(rt.state.pending.is_some(), "Return on Review sends");
    }

    #[test]
    fn submitting_nothing_asks_first() {
        let mut rt = rt();
        let req = demo_requests().remove(0);
        rt.update(move |s, _| s.arrive(req, None));
        rt.frame(0.0);
        key(&mut rt, Key::Enter, Mods { cmd: true, ..Mods::default() });
        assert!(rt.state.pending.is_none() && rt.state.calls.len() == 1, "first ⌘↵ on an untouched call only explains");
        key(&mut rt, Key::Enter, Mods { cmd: true, ..Mods::default() });
        assert!(rt.state.pending.is_some(), "a second ⌘↵ within 3 s skips them all");
    }

    #[test]
    fn keys_work_after_leaving_a_field_and_with_a_focused_button() {
        let mut rt = rt();
        let req = demo_requests().remove(0);
        rt.update(move |s, _| s.arrive(req, None));
        rt.frame(0.0);
        key(&mut rt, Key::Text("/".into()), Mods::default());
        assert!(rt.state.typing());
        key(&mut rt, Key::Escape, Mods::default());
        for _ in 0..3 { rt.frame(1.0 / 60.0); }
        assert!(!rt.state.typing(), "Esc leaves the field");
        key(&mut rt, Key::Right, Mods::default());
        assert_eq!(rt.state.calls[0].qi, 1, "→ moves on after Esc");
        // Click a button so it holds focus; Tab still steps questions.
        let (x, y) = rt.find("help-toggle").unwrap();
        rt.pointer_down(x, y); rt.pointer_up(x, y); rt.frame(1.0 / 60.0);
        key(&mut rt, Key::Escape, Mods::default());
        key(&mut rt, Key::Tab, Mods::default());
        assert!(rt.state.calls[0].review, "Tab from Q2 lands on the review page");
        // A key pick of an option with a preview stays put and nudges the next chip instead.
        key(&mut rt, Key::Tab, Mods::default());
        assert_eq!(rt.state.calls[0].qi, 0);
        key(&mut rt, Key::Text("2".into()), Mods::default());
        for _ in 0..50 { rt.frame(1.0 / 60.0); }
        assert_eq!(rt.state.calls[0].qi, 0, "stays to read the preview");
        assert!(rt.find("next-hint").is_some(), "the next step is pointed out");
        // A key pick of an option without a preview, on a fresh question, moves on by itself.
        key(&mut rt, Key::Right, Mods::default());
        let req = demo_requests().remove(0);
        rt.update(move |s, _| { s.calls.clear(); s.sel = None; s.arrive(req, None); });
        rt.frame(0.0);
        key(&mut rt, Key::Text("3".into()), Mods::default());
        for _ in 0..50 { rt.frame(1.0 / 60.0); }
        assert_eq!(rt.state.calls[0].qi, 1, "auto-advance after a key pick with nothing to read");
    }

    /// The tinted tab is the question on screen: its puck sits in that tab, and the next tab only gets a small arrow.
    fn assert_tab_is_shown(rt: &rune::Runtime<Huddle>, settled: bool, what: &str) {
        let u = &rt.state.calls[0];
        assert!(rt.find("nudge").is_none(), "{what}: no second highlight");
        if !settled { return; }
        let want = if u.review { "step-review".to_string() } else { format!("step-{}", u.qi) };
        assert_eq!(rt.find("rv-0").is_some(), u.review, "{what}: the shown page matches");
        let (px, py) = rt.find("step-puck").expect("puck");
        let [x, y, w, h] = rt.presented(&want).expect("chip").0;
        assert!(px >= x && px <= x + w && py >= y && py <= y + h, "{what}: the highlight is on {want}, not elsewhere ({px},{py}) vs {x},{y},{w},{h}");
    }

    #[test]
    fn the_highlighted_tab_is_always_the_question_shown() {
        for size in [(720.0, 560.0), (1280.0, 800.0)] {
            let mut rt = rt_sized(size);
            rt.update(|s, _| { s.calls.clear(); s.sel = None; s.arrive(demo_requests().remove(0), None); });
            for _ in 0..30 { rt.frame(1.0 / 60.0); }
            // A click pick (Magic links, no preview) stays on Q1: only Q1's tab is lit, Q2 just gets an arrow.
            rt.update(|_, tx| tx.scroll_into_view("opt-2"));
            for _ in 0..40 { rt.frame(1.0 / 60.0); }
            let (x, y) = rt.find("opt-2").unwrap();
            rt.pointer_move(x, y); rt.pointer_down(x, y); rt.pointer_up(x, y);
            for f in 0..90 { rt.frame(1.0 / 60.0); assert_tab_is_shown(&rt, f > 20, "after a click pick"); }
            assert_eq!(rt.state.calls[0].qi, 0);
            assert!(rt.find("next-hint").is_some());
                        key(&mut rt, Key::Right, Mods::default());
            for f in 0..60 { rt.frame(1.0 / 60.0); assert_tab_is_shown(&rt, f > 25, "on Q2"); }
            key(&mut rt, Key::Right, Mods::default());
            for f in 0..60 { rt.frame(1.0 / 60.0); assert_tab_is_shown(&rt, f > 25, "on Review"); }
            key(&mut rt, Key::Tab, Mods { shift: true, ..Mods::default() });
            for f in 0..60 { rt.frame(1.0 / 60.0); assert_tab_is_shown(&rt, f > 25, "shift-Tab back to Q2"); }
            key(&mut rt, Key::Left, Mods::default());
            for f in 0..60 { rt.frame(1.0 / 60.0); assert_tab_is_shown(&rt, f > 25, "left to Q1"); }
            // A key pick with nothing to read advances after its delay; every frame on the way agrees.
            rt.update(|s, _| { s.calls[0].call.clear(0); });
            key(&mut rt, Key::Text("3".into()), Mods::default());
            let mut last = rt.state.calls[0].qi;
            let mut since = 0;
            for _ in 0..90 {
                rt.frame(1.0 / 60.0);
                let q = rt.state.calls[0].qi;
                if q != last { last = q; since = 0; } else { since += 1; }
                assert_tab_is_shown(&rt, since > 25, "during the auto-advance delay");
            }
            assert_eq!(rt.state.calls[0].qi, 1);
            // Clicking a tab shows that question and lights that tab.
            let (x, y) = rt.find("step-0").unwrap();
            rt.pointer_move(x, y); rt.pointer_down(x, y); rt.pointer_up(x, y);
            for f in 0..60 { rt.frame(1.0 / 60.0); assert_tab_is_shown(&rt, f > 25, "after clicking Q1's tab"); }
            assert_eq!(rt.state.calls[0].qi, 0);
        }
    }

    #[test]
    fn clear_answer_unpicks_and_clears_other_text() {
        let mut rt = rt_sized((1280.0, 800.0));
        rt.update(|s, _| { s.calls.clear(); s.sel = None; s.arrive(demo_requests().remove(1), None); });
        for _ in 0..30 { rt.frame(1.0 / 60.0); }
        assert!(rt.find("clear-1").is_none(), "nothing to clear yet: no control");
        key(&mut rt, Key::Text("2".into()), Mods::default());
        for _ in 0..60 { rt.frame(1.0 / 60.0); }
        let q = rt.state.calls[0].qi;
        assert!(rt.state.calls[0].call.answered(q) && q == 0, "Centered card has a preview, so it stays");
        assert!(rt.find("clear-1").is_some(), "an answered question offers Clear answer");
        let (x, y) = rt.find("clear-1").unwrap();
        rt.pointer_move(x, y); rt.pointer_down(x, y); rt.pointer_up(x, y);
        for _ in 0..30 { rt.frame(1.0 / 60.0); }
        assert!(!rt.state.calls[0].call.answered(q) && rt.find("clear-1").is_none(), "the chip clears it and goes away");
        assert_eq!(rt.state.calls[0].focus[q], 1, "focus stays on the option that was picked");
        // Backspace clears too, including the Something else text; Space on the picked single choice lets it go.
        key(&mut rt, Key::Text("o".into()), Mods::default());
        rt.key(KeyEvent { key: Key::Text("my own".into()), mods: Mods::default() }); rt.frame(1.0 / 60.0);
        assert!(rt.state.calls[0].call.answered(q));
        key(&mut rt, Key::Escape, Mods::default());
        for _ in 0..3 { rt.frame(1.0 / 60.0); }
        key(&mut rt, Key::Backspace, Mods::default());
        assert!(!rt.state.calls[0].call.answered(q) && rt.state.calls[0].other[q].text.is_empty() && !rt.state.typing());
        key(&mut rt, Key::Text("1".into()), Mods::default());
        key(&mut rt, Key::Text(" ".into()), Mods::default());
        assert!(!rt.state.calls[0].call.answered(q), "Space on the picked choice clears it");
        // Multi-select: clears every pick. A pending auto-advance does not fire after a clear.
        key(&mut rt, Key::Right, Mods::default());
        for _ in 0..30 { rt.frame(1.0 / 60.0); }
        let m = rt.state.calls[0].qi;
        for k in ["1", "2"] { key(&mut rt, Key::Text(k.into()), Mods::default()); }
        assert_eq!(rt.state.calls[0].call.q[m].picked.len(), 2);
        key(&mut rt, Key::Delete, Mods::default());
        assert!(rt.state.calls[0].call.q[m].picked.is_empty());
        rt.update(|s, _| { s.calls[0].qi = 0; });
        key(&mut rt, Key::Text("3".into()), Mods::default());
        assert!(rt.state.advance_at.is_some());
        key(&mut rt, Key::Backspace, Mods::default());
        for _ in 0..60 { rt.frame(1.0 / 60.0); }
        assert_eq!(rt.state.calls[0].qi, 0, "clearing cancels the auto-advance");
    }

    #[test]
    fn down_past_the_last_option_enters_the_note_and_up_returns() {
        let mut rt = rt_sized((1280.0, 800.0));
        rt.update(|s, _| { s.calls.clear(); s.sel = None; s.arrive(demo_requests().remove(0), None); });
        for _ in 0..30 { rt.frame(1.0 / 60.0); }
        for _ in 0..3 { key(&mut rt, Key::Down, Mods::default()); }
        assert_eq!(rt.state.calls[0].focus[0], 3, "focus reached Something else");
        assert!(!rt.state.typing());
        key(&mut rt, Key::Down, Mods::default());
        for _ in 0..20 { rt.frame(1.0 / 60.0); }
        assert!(rt.state.typing() && rt.state.calls[0].drawer == state::Drawer::Note, "Down from the last option lands in the note");
        rt.key(KeyEvent { key: Key::Text("two\nlines".into()), mods: Mods::default() }); rt.frame(1.0 / 60.0);
        key(&mut rt, Key::Up, Mods::default());
        assert!(rt.state.typing(), "Up on the second line moves the caret, not out of the note");
        key(&mut rt, Key::Up, Mods::default());
        for _ in 0..3 { rt.frame(1.0 / 60.0); }
        assert!(!rt.state.typing(), "Up on the first line leaves the note");
        assert_eq!(rt.state.calls[0].focus[0], 3, "…to the last option");
    }

    #[test]
    fn a_reply_can_be_copied_or_added_to_the_note() {
        let mut rt = rt_sized((1280.0, 800.0));
        rt.update(|s, _| { s.calls.clear(); s.sel = None; s.arrive(demo_requests().remove(0), None); });
        rt.update(|s, _| {
            let t = &mut s.calls[0].call.threads[0];
            t.push(huddle_core::ChatMsg { mine: true, text: "why?".into(), time: std::time::SystemTime::now(), live: false, failed: false, tool: None, pick: None });
            t.push(huddle_core::ChatMsg { mine: false, text: "Because PKCE.".into(), time: std::time::SystemTime::now(), live: false, failed: false, tool: None, pick: None });
        });
        for _ in 0..30 { rt.frame(1.0 / 60.0); }
        assert!(rt.find("copy-msg-1").is_some());
        let (x, y) = rt.find("note-msg-1").unwrap();
        rt.pointer_move(x, y); rt.pointer_down(x, y); rt.pointer_up(x, y); rt.frame(1.0 / 60.0);
        assert_eq!(rt.state.calls[0].call.q[0].note, "Because PKCE.");
        assert_eq!(rt.state.calls[0].note[0].text, "Because PKCE.");
        rt.update(|s, _| s.add_to_note(1, 0, "More."));
        assert_eq!(rt.state.calls[0].call.q[0].note, "Because PKCE.\nMore.");
    }

    #[test]
    fn hover_previews_show_in_a_fixed_dock_and_move_nothing() {
        for size in [(720.0, 900.0), (1000.0, 700.0)] {
            let mut rt = rt_sized(size);
            rt.update(|s, _| { s.calls.clear(); s.sel = None; s.arrive(demo_requests().remove(0), None); });
            for _ in 0..40 { rt.frame(1.0 / 60.0); }
            let shown = |rt: &rune::Runtime<Huddle>| rt.state.calls[0].preview(0).map(|p| p.0);
            let keys = ["opt-0", "opt-1", "opt-2", "dock-1-0", "scroll-1", "bar"];
            let at = |rt: &rune::Runtime<Huddle>| keys.map(|k| rt.presented(k).map(|p| p.0));
            assert!(rt.find("dock-1-0").is_some(), "{size:?}: a question with previews reserves the dock");
            assert!(rt.find("dockpv-0").is_some(), "{size:?}: it shows the focused option at rest");
            let rest = at(&rt);
            // Pointer from the centre of option 1 down through the gap to option 2: the dock follows, never blinks.
            let (x, y1) = rt.find("opt-1").unwrap();
            let (_, y2) = rt.find("opt-2").unwrap();
            let mut seen = Vec::new();
            for i in 0..=40 {
                rt.pointer_move(x, y1 + (y2 - y1) * i as f32 / 40.0);
                for _ in 0..3 { rt.frame(1.0 / 60.0); }
                assert_eq!(at(&rt), rest, "{size:?}: no row or panel moves while hovering");
                let o = shown(&rt);
                if seen.last() != Some(&o) { seen.push(o); }
            }
            assert_eq!(seen, [Some(1)], "{size:?}: hovering Magic links (no preview) keeps the last preview, no blink: {seen:?}");
            let (_, y0) = rt.find("opt-0").unwrap();
            rt.pointer_move(x, y0); for _ in 0..30 { rt.frame(1.0 / 60.0); }
            assert_eq!(shown(&rt), Some(0));
            rt.pointer_move(x, y1); for _ in 0..30 { rt.frame(1.0 / 60.0); }
            assert_eq!(shown(&rt), Some(1));
            assert!(rt.find("dockpv-1").is_some(), "{size:?}: the hovered option's preview is in the dock");
            // Pointer leaves: after a short delay the dock returns to the focused option.
            rt.pointer_move(5.0, 5.0);
            for _ in 0..3 { rt.frame(1.0 / 60.0); }
            assert_eq!(shown(&rt), Some(1), "a short hover-out delay");
            for _ in 0..30 { rt.frame(1.0 / 60.0); }
            assert_eq!(shown(&rt), Some(0));
            assert_eq!(at(&rt), rest);
            // Keyboard focus is fixed in the dock; a pick keeps it there after the pointer leaves.
            key(&mut rt, Key::Down, Mods::default());
            for _ in 0..30 { rt.frame(1.0 / 60.0); }
            assert_eq!(shown(&rt), Some(1));
            assert_eq!(at(&rt), rest);
            rt.pointer_move(x, y0); rt.pointer_down(x, y0); rt.pointer_up(x, y0);
            rt.pointer_move(5.0, 5.0); for _ in 0..30 { rt.frame(1.0 / 60.0); }
            assert_eq!(shown(&rt), Some(0), "the picked option stays in the dock");
            assert!(rt.find("hover-preview").is_none() && rt.find("inline-pv-1").is_none());
        }
    }

    #[test]
    fn the_dock_is_only_reserved_for_questions_with_previews() {
        let mut rt = rt_sized((720.0, 560.0));
        rt.update(|s, _| { s.calls.clear(); s.sel = None; s.arrive(demo_requests().remove(1), None); s.calls[0].qi = 1; });
        for _ in 0..40 { rt.frame(1.0 / 60.0); }
        assert!(rt.find("opt-1").is_some() && rt.find("dock").is_none(), "Steps has no previews: no dock");
        rt.update(|s, _| s.calls[0].qi = 0);
        for _ in 0..40 { rt.frame(1.0 / 60.0); }
        assert!(rt.find("dock").is_some(), "Layout has previews: dock");
        let mut rt = rt_sized((1280.0, 800.0));
        rt.update(|s, _| { s.calls.clear(); s.sel = None; s.arrive(demo_requests().remove(0), None); });
        for _ in 0..40 { rt.frame(1.0 / 60.0); }
        assert!(rt.find("dock").is_none() && rt.find("preview-1-0").is_some(), "wide: the pane sits beside the options instead");
    }

    #[test]
    fn a_question_without_previews_has_no_preview_pane() {
        let mut rt = rt();
        rt.update(|s, _| { s.calls.clear(); s.sel = None; s.arrive(demo_requests().remove(2), None); s.calls[0].call.request.questions[0].options.iter_mut().for_each(|o| o.preview = None); });
        for _ in 0..30 { rt.frame(1.0 / 60.0); }
        assert!(rt.find("opt-1").is_some() && rt.find("pv-none").is_none() && rt.find("preview-1-0").is_none() && rt.find("has-preview").is_none());
    }

    #[test]
    fn the_discussion_is_always_open_even_in_a_popup_window() {
        for size in [(720.0, 560.0), (1280.0, 800.0)] {
            let mut rt = rt_sized(size);
            rt.update(|s, _| s.arrive(demo_requests().remove(0), None));
            for _ in 0..30 { rt.frame(1.0 / 60.0); }
            assert!(rt.find("chat").is_some() && rt.find("field-chat-1-0").is_some(), "chat visible at {size:?}");
            assert!(rt.find("discuss-toggle").is_none() && rt.find("chat-close").is_none());
            key(&mut rt, Key::Escape, Mods::default());
            key(&mut rt, Key::Command('/'), Mods { cmd: true, ..Mods::default() });
            assert!(rt.state.typing() && rt.find("chat").is_some(), "cmd+/ focuses the box and never closes it");
        }
    }

    #[test]
    fn the_theme_switches_and_changes_the_look() {
        let mut rt = rt();
        assert_eq!(rt.state.prefs.theme, "Paper Blue", "white and blue by default");
        rt.update(|s, _| s.set_named_theme("Dark"));
        assert!(Look::named(&rt.state.prefs.theme).dark);
        rt.update(|s, _| s.step_theme(1));
        assert_eq!(rt.state.prefs.theme, "Paper Blue", "Next Theme wraps round");
        rt.update(|s, _| s.step_theme(1));
        assert_eq!(rt.state.prefs.theme, "Paper Orange");
        let (x, y) = rt.find("theme-btn").unwrap();
        rt.pointer_down(x, y); rt.pointer_up(x, y);
        for _ in 0..20 { rt.frame(1.0 / 60.0); }
        assert!(rt.find("theme-menu").is_some() && rt.find("theme-2").is_some(), "the picker lists every theme");
    }

    fn chat_edit(rt: &rune::Runtime<Huddle>) -> (String, usize, usize) { let e = &rt.state.calls[0].chat[0]; (e.text.clone(), e.anchor, e.focus) }

    #[test]
    fn chat_box_edits_like_a_text_field() {
        let mut rt = rt();
        rt.update(|s, _| s.arrive(demo_requests().remove(0), None));
        rt.frame(0.0);
        let none = Mods::default();
        let (alt, cmd, shift) = (Mods { alt: true, ..none }, Mods { cmd: true, ..none }, Mods { shift: true, ..none });
        key(&mut rt, Key::Text("/".into()), none);
        rt.key(KeyEvent { key: Key::Text("hello brave world".into()), mods: none }); rt.frame(1.0 / 60.0);
        key(&mut rt, Key::Left, alt);
        assert_eq!(chat_edit(&rt), ("hello brave world".into(), 12, 12), "⌥← moves a word");
        key(&mut rt, Key::Left, Mods { shift: true, alt: true, ..none });
        assert_eq!((chat_edit(&rt).1, chat_edit(&rt).2), (12, 6), "⇧⌥← selects a word");
        key(&mut rt, Key::Command('a'), cmd);
        assert_eq!((chat_edit(&rt).1, chat_edit(&rt).2), (0, 17), "⌘A selects all");
        key(&mut rt, Key::Left, cmd); key(&mut rt, Key::Right, cmd);
        assert_eq!(chat_edit(&rt).2, 17, "⌘← / ⌘→ go to the line ends");
        key(&mut rt, Key::Backspace, alt);
        assert_eq!(chat_edit(&rt).0, "hello brave ", "⌥⌫ deletes a word");
        key(&mut rt, Key::Command('z'), cmd);
        assert_eq!(chat_edit(&rt).0, "hello brave world", "⌘Z undoes it");
        key(&mut rt, Key::Command('z'), Mods { cmd: true, ..shift });
        assert_eq!(chat_edit(&rt).0, "hello brave ", "⌘⇧Z redoes it");
        key(&mut rt, Key::Backspace, cmd);
        assert_eq!(chat_edit(&rt).0, "", "⌘⌫ deletes to the line start");
        rt.key(KeyEvent { key: Key::Text("é 😀 日本".into()), mods: none }); rt.frame(1.0 / 60.0);
        key(&mut rt, Key::Left, none); key(&mut rt, Key::Backspace, none);
        assert_eq!(chat_edit(&rt).0, "é 😀 本", "backspace removes one CJK character, never half a glyph");
        key(&mut rt, Key::Enter, shift);
        assert!(chat_edit(&rt).0.contains('\n') && rt.state.calls[0].call.threads[0].is_empty(), "⇧↵ is a new line, not a send");
    }

    #[test]
    fn a_long_thread_follows_its_bottom_until_you_scroll_up() {
        unsafe { std::env::set_var("HUDDLE_FAKE_AGENT", "1") };
        let mut rt = rt();
        rt.update(|s, _| {
            s.arrive(demo_requests().remove(0), None);
            for i in 0..30 {
                s.calls[0].call.threads[0].push(huddle_core::ChatMsg { mine: i % 2 == 0, text: format!("message number {i} with enough words to wrap onto a second line in the narrow pane"),
                    time: std::time::SystemTime::now(), live: false, failed: false, tool: None, pick: None });
            }
        });
        for _ in 0..60 { rt.frame(1.0 / 60.0); }
        assert!(!rt.state.thread_away && rt.find("jump-pill").is_none(), "opens at the bottom");
        let (x, y) = rt.find("thread-1-0").unwrap();
        rt.wheel(x + 10.0, y + 100.0, 600.0);
        for _ in 0..30 { rt.frame(1.0 / 60.0); }
        assert!(rt.state.thread_away && rt.find("jump-pill").is_some(), "scrolled up: a Jump to latest pill appears");
        let (px, py) = rt.find("jump-pill").unwrap();
        rt.pointer_down(px, py); rt.pointer_up(px, py);
        for _ in 0..90 { rt.frame(1.0 / 60.0); }
        assert!(!rt.state.thread_away && rt.find("jump-pill").is_none(), "the pill takes you back and goes away");
    }

    #[test]
    fn quit_asks_when_calls_wait_then_releases_them_and_the_socket() {
        let path = std::env::temp_dir().join(format!("hn-quit-{}.sock", std::process::id()));
        let (tx, rx) = mpsc::channel();
        let tx = Mutex::new(tx);
        server::listen(&path, move |e| { tx.lock().unwrap().send(e).unwrap(); }).unwrap();
        let mut rt = rt();
        let p = path.clone();
        let req = demo_requests().remove(2);
        let client = std::thread::spawn(move || server::ask(&p, &req));
        let ServerEvent::Arrived { id, request, reply } = rx.recv().unwrap() else { panic!() };
        rt.update(move |s, _| { s.arrive(request, Some((id, reply))); s.socket_owned = Some(path.clone()); });
        assert!(rt.state.quit_gate() == false && rt.state.quit_confirm, "a waiting call: the first quit asks");
        for _ in 0..20 { rt.frame(1.0 / 60.0); }
        assert!(rt.find("quit-go").is_some() && rt.find("quit-keep").is_some());
        key(&mut rt, Key::Escape, Mods::default());
        assert!(!rt.state.quit_confirm, "Esc keeps the app open");
        assert!(!rt.state.quit_gate() && rt.state.quit_gate(), "asking again, then confirming, lets it quit");
        let sock = rt.state.socket_owned.clone().unwrap();
        rt.update(|s, _| s.shutdown());
        let r = client.join().unwrap().expect("the hook sees a clean close, not a hang");
        assert!(r.is_none(), "no answer: the agent falls back to Claude Code's own dialog");
        assert!(!sock.exists(), "the socket file is removed on quit");
        let mut idle = rt_sized((900.0, 600.0));
        assert!(idle.state.quit_gate(), "nothing waiting: quits at once");
        idle.frame(0.0);
    }

    #[test]
    fn a_taken_live_socket_is_explained_with_retry_and_retry_takes_it() {
        let path = std::env::temp_dir().join(format!("hn-live-{}.sock", std::process::id()));
        let _ = std::fs::remove_file(&path);
        server::listen(&path, |_| {}).unwrap();
        let mut rt = rt();
        let e = std::io::Error::from(std::io::ErrorKind::AddrInUse);
        let shown = path.display().to_string();
        let msg = blocked_message(&e, &shown);
        assert!(msg.contains("Swift") && msg.contains(&shown) && msg.contains("Retry"));
        rt.update(move |s, _| { s.mode = Mode::Live; s.socket = shown; s.live_blocked = Some(msg); });
        for _ in 0..20 { rt.frame(1.0 / 60.0); }
        assert!(rt.find("live-retry").is_some() && rt.find("live-quit").is_some(), "the window says why and offers Retry");
        // Still taken: Retry keeps the message. A handle comes from building the app by hand.
        let spec = AppSpec::<Huddle> { on_key: Some(state::on_key), poll: Some(state::poll), ..AppSpec::new("Huddle", (900.0, 600.0), || Huddle::new(Mode::Live, Prefs::default()), view::view) };
        let app = App::new(spec);
        let handle = app.handle();
        let mut rt = app.headless_runtime((900.0, 600.0), Env::new(false, 1.0));
        let (p2, m2) = (path.display().to_string(), blocked_message(&e, &path.display().to_string()));
        rt.update(move |s, _| { s.handle = Some(handle); s.socket = p2; s.live_blocked = Some(m2); });
        rt.update(|s, _| s.retry_listen());
        assert!(rt.state.live_blocked.is_some() && rt.state.socket_owned.is_none(), "the other app still owns it");
        // The other app lets go (its socket file goes, as when it quits); Retry now takes it.
        let _ = std::fs::remove_file(&path);
        rt.update(|s, _| s.retry_listen());
        assert!(rt.state.live_blocked.is_none() && rt.state.socket_owned.is_some(), "Retry takes the socket once it is free");
        assert!(std::os::unix::net::UnixStream::connect(&path).is_ok());
        rt.update(|s, _| s.shutdown());
        let _ = std::fs::remove_file(&path);
    }

    #[test]
    fn double_and_triple_click_select_a_word_then_the_line() {
        let mut rt = rt();
        rt.update(|s, _| s.arrive(demo_requests().remove(0), None));
        rt.frame(0.0);
        key(&mut rt, Key::Text("/".into()), Mods::default());
        rt.update(|s, _| s.calls[0].chat[0].replace_text("alpha beta gamma"));
        for _ in 0..10 { rt.frame(1.0 / 60.0); }
        let (x, y) = rt.find("field-chat-1-0").unwrap();
        let click = |rt: &mut rune::Runtime<Huddle>| { rt.pointer_down(x + 40.0, y + 14.0); rt.pointer_up(x + 40.0, y + 14.0); rt.frame(1.0 / 120.0); };
        click(&mut rt); click(&mut rt);
        let e = &rt.state.calls[0].chat[0];
        let word = &e.text[e.anchor.min(e.focus)..e.anchor.max(e.focus)];
        assert!(!word.is_empty() && !word.contains(' ') && "alpha beta gamma".contains(word), "double-click selects one word, got {word:?}");
        click(&mut rt);
        let e = &rt.state.calls[0].chat[0];
        assert_eq!((e.anchor.min(e.focus), e.anchor.max(e.focus)), (0, 16), "triple-click selects the whole line");
    }
}
