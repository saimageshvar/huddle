mod app;
mod dock;
mod palette;
mod theme;
mod view;

use app::{Huddle, Msg};
use gpui::*;
use gpui_component::{Root, ThemeMode};
use huddle_core::{fixtures::demo_requests, listen, socket_path};

actions!(huddle, [Quit]);

struct Opts { live: bool, theme: Option<ThemeMode>, shot: Option<String>, empty: bool, size: (f32, f32) }

fn opts() -> Opts {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let val = |k: &str| a.iter().position(|x| x == k).and_then(|i| a.get(i + 1)).cloned();
    Opts {
        live: a.iter().any(|x| x == "--live"),
        theme: val("--theme").map(|t| if t == "dark" { ThemeMode::Dark } else { ThemeMode::Light }),
        shot: val("--shot"),
        empty: a.iter().any(|x| x == "--empty"),
        size: val("--size").and_then(|v| v.split_once('x').and_then(|(w, h)| Some((w.parse().ok()?, h.parse().ok()?)))).unwrap_or((1280., 820.)),
    }
}

fn main() {
    let o = opts();
    if o.shot.as_deref() == Some("chat") { unsafe { std::env::set_var("HUDDLE_FAKE_AGENT", "1") }; }
    let path = socket_path(o.live, "gpui");
    let (tx, rx) = futures::channel::mpsc::unbounded::<Msg>();
    let stx = tx.clone();
    if let Err(e) = listen(&path, move |ev| { let _ = stx.unbounded_send(Msg::Server(ev)); }) {
        if e.kind() == std::io::ErrorKind::AddrInUse && o.live {
            eprintln!("huddle-gpui: another Huddle is answering on {}. Quit Huddle first, then run --live again.", path.display());
        } else {
            eprintln!("huddle-gpui: cannot listen on {}: {e}", path.display());
        }
        std::process::exit(1);
    }
    let sock = path.display().to_string().replace(&std::env::var("HOME").unwrap_or_default(), "~");
    eprintln!("huddle-gpui: listening on {}", path.display());

    gpui_platform::application().with_assets(gpui_kit_assets::Assets).run(move |cx: &mut App| {
        gpui_component::init(cx);
        let saved = app::UiState::load().theme.map(|t| if t == "dark" { ThemeMode::Dark } else { ThemeMode::Light });
        // --theme wins, then the last choice made with ⌘⇧L, then the system appearance.
        let mode = o.theme.or(if o.shot.is_some() { None } else { saved }).unwrap_or_else(|| if matches!(cx.window_appearance(), WindowAppearance::Dark | WindowAppearance::VibrantDark) { ThemeMode::Dark } else { ThemeMode::Light });
        theme::apply(mode, None, cx);
        cx.bind_keys([KeyBinding::new("cmd-q", Quit, None)]);
        cx.on_action(|_: &Quit, cx| cx.quit());
        cx.set_menus(vec![Menu { name: "Huddle".into(), items: vec![MenuItem::action("Quit Huddle", Quit)], disabled: false }]);
        let bounds = Bounds::centered(None, size(px(o.size.0), px(o.size.1)), cx);
        let opts = WindowOptions {
            window_bounds: Some(WindowBounds::Windowed(bounds)),
            titlebar: Some(TitlebarOptions { title: Some("Huddle".into()), appears_transparent: true, traffic_light_position: Some(point(px(16.), px(17.))) }),
            window_min_size: Some(size(px(720.), px(520.))),
            app_id: Some("dev.huddle.next.gpui".into()),
            ..Default::default()
        };
        let live = o.live;
        let path = path.clone();
        let shot = o.shot.clone();
        let empty = o.empty || shot.as_deref() == Some("idle");
        cx.open_window(opts, |window, cx| {
            let view = cx.new(|cx| {
                let mut h = Huddle::new(rx, tx, path.clone(), sock, live, !live, window, cx);
                if !live && !empty {
                    for (i, r) in demo_requests().into_iter().enumerate() { h.add_call(1000 + i as u64, r, None, window, cx); }
                }
                if let Some(s) = &shot { h.preset(s, window, cx); }
                h
            });
            cx.new(|cx| Root::new(view, window, cx))
        }).unwrap();
        cx.on_window_closed(|cx, _| cx.quit()).detach();
        cx.activate(true);
    });
}
