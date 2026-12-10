//! Arrival signal: Dock badge with the waiting count, one bounce, and the window brought forward
//! without taking key focus from whatever the user is typing in.

use std::cell::RefCell;

thread_local! {
    static WINDOW: RefCell<Option<rune::WindowHandle>> = const { RefCell::new(None) };
}

/// Where the window was when the app last quit: physical pixels (frame x, y, content w, h) and the display scale.
#[derive(serde::Serialize, serde::Deserialize, Clone, Copy, PartialEq, Debug)]
pub struct Frame { pub x: i32, pub y: i32, pub w: u32, pub h: u32, pub scale: f64 }

fn frame_path() -> std::path::PathBuf { huddle_core::wire::huddle_home().join("next-window.json") }

/// A saved frame is reused only if its top-left corner is on the display the window opened on, with room to grab it.
pub fn frame_fits(f: &Frame, display: ((i32, i32), (u32, u32))) -> bool {
    let ((dx, dy), (dw, dh)) = display;
    f.x >= dx - 40 && f.y >= dy && f.x < dx + dw as i32 - 120 && f.y < dy + dh as i32 - 120 && f.w >= 200 && f.h >= 200
}

/// Reopens the window where it was (size and place), unless that spot is no longer on screen.
fn restore_frame(w: &rune::WindowHandle) {
    let Some(f) = std::fs::read(frame_path()).ok().and_then(|d| serde_json::from_slice::<Frame>(&d).ok()) else { return };
    let Some(p) = w.placement() else { return };
    if p.maximized || p.full_screen { return; }
    if !p.work_area.or(p.display).is_some_and(|d| frame_fits(&f, d)) { return; }
    w.resize(((f.w as f64 / f.scale) as f32, (f.h as f64 / f.scale) as f32));
    w.set_position((f.x, f.y));
}

/// Remembers the window's frame for the next start.
pub fn save_frame() {
    let Some(p) = WINDOW.with(|c| c.borrow().as_ref().and_then(|w| w.placement())) else { return };
    if p.maximized || p.minimized || p.full_screen { return; }
    let f = Frame { x: p.position.0, y: p.position.1, w: p.content_size.0, h: p.content_size.1, scale: p.scale };
    if let Ok(d) = serde_json::to_vec(&f) { let _ = std::fs::write(frame_path(), d); }
}

pub fn remember_window(w: &rune::WindowHandle) {
    let first = WINDOW.with(|c| c.borrow().is_none());
    WINDOW.with(|c| *c.borrow_mut() = Some(w.clone()));
    if first && rune::tooling::headless_run().is_none() { restore_frame(w); }
    #[cfg(target_os = "macos")]
    ensure_tray();
}

#[cfg(target_os = "macos")]
static APP: std::sync::OnceLock<rune::AppHandle<crate::state::Huddle>> = std::sync::OnceLock::new();

#[cfg(target_os = "macos")]
thread_local! {
    static TRAY: RefCell<Option<rune::Tray>> = const { RefCell::new(None) };
}

/// Lets the menu bar item reach the app (set once, before the loop runs).
pub fn connect(h: &rune::AppHandle<crate::state::Huddle>) {
    #[cfg(target_os = "macos")]
    let _ = APP.set(h.clone());
    #[cfg(not(target_os = "macos"))]
    let _ = h;
}

/// The menu bar mark: the letter H in a rounded outline, drawn as a template image so macOS tints it.
#[cfg(target_os = "macos")]
fn tray_icon() -> rune::TrayIcon {
    const N: usize = 36;
    let mut px = vec![0u8; N * N * 4];
    let (lo, hi) = (3.0f32, N as f32 - 3.0);
    for y in 0..N {
        for x in 0..N {
            let (fx, fy) = (x as f32 + 0.5, y as f32 + 0.5);
            let (dx, dy) = ((fx - N as f32 / 2.0).abs() - (hi - lo) / 2.0 + 7.0, (fy - N as f32 / 2.0).abs() - (hi - lo) / 2.0 + 7.0);
            let d = dx.max(0.0).hypot(dy.max(0.0)) + dx.max(dy).min(0.0) - 7.0;
            let ring = (1.2 - d.abs()).clamp(0.0, 1.0);
            let bar = |x0: f32, x1: f32, y0: f32, y1: f32| (fx >= x0 && fx <= x1 && fy >= y0 && fy <= y1) as u8 as f32;
            let h = bar(11.0, 14.5, 10.0, 26.0).max(bar(21.5, 25.0, 10.0, 26.0)).max(bar(11.0, 25.0, 16.5, 19.5));
            px[(y * N + x) * 4 + 3] = (ring.max(h) * 255.0) as u8;
        }
    }
    rune::TrayIcon::rgba(N as u32, N as u32, px).template(true)
}

#[cfg(target_os = "macos")]
fn ensure_tray() {
    if headless() || TRAY.with(|t| t.borrow().is_some()) { return; }
    let Some(h) = APP.get().cloned() else { return };
    let spec = rune::TraySpec::new("dev.huddle.next.rune", "Huddle", tray_icon()).tooltip("Huddle");
    let made = rune::Tray::new(spec, move |ev| {
        let id = match ev { rune::TrayEvent::Menu(id) => id, rune::TrayEvent::Activate { .. } => "open".into(), _ => return };
        h.update(move |s, tx| {
            raise();
            if let Some(n) = id.strip_prefix("huddle-call:") { s.open_url(&format!("huddle-call:{n}"), tx); }
            else if id == "quit" && s.quit_gate() { tx.quit(); }
        });
    });
    if let Ok(t) = made {
        TRAY.with(|c| *c.borrow_mut() = Some(t));
        if let Some(h) = APP.get() { h.update(|s, _| s.signal_dock()); }
    }
}

#[cfg(target_os = "macos")]
fn headless() -> bool { rune::tooling::headless_run().is_some() }

/// Brings the window forward and gives it the keyboard (a menu bar click is a deliberate act).
#[cfg(target_os = "macos")]
fn raise() {
    use objc2::MainThreadMarker;
    use objc2_app_kit::NSApplication;
    if let Some(mtm) = MainThreadMarker::new() { NSApplication::sharedApplication(mtm).activate(); }
    WINDOW.with(|c| if let Some(w) = c.borrow().as_ref() { w.show(); w.focus(); });
}

/// The menu bar item: the waiting count beside the mark, and a menu listing the waiting calls.
pub fn tray_update(waiting: usize, calls: &[(u64, String)]) {
    #[cfg(target_os = "macos")]
    TRAY.with(|t| if let Some(t) = t.borrow().as_ref() {
        t.set_title(if waiting > 0 { waiting.to_string() } else { String::new() });
        t.set_tooltip(if waiting == 0 { "Huddle: nothing waiting".to_string() } else { format!("Huddle: {waiting} waiting") });
        let mut items = vec![rune::TrayItem::Action { id: "head".into(), label: if waiting == 0 { "Nothing waiting".into() } else { format!("{waiting} waiting") }, enabled: false }];
        items.extend(calls.iter().map(|(id, name)| rune::TrayItem::action(format!("huddle-call:{id}"), name.clone())));
        items.push(rune::TrayItem::Separator);
        items.push(rune::TrayItem::action("open", "Open Huddle"));
        items.push(rune::TrayItem::action("quit", "Quit"));
        t.set_menu(items);
    });
    #[cfg(not(target_os = "macos"))]
    let _ = (waiting, calls);
}

pub fn badge(n: usize) {
    WINDOW.with(|c| {
        if let Some(w) = c.borrow().as_ref() {
            w.set_taskbar(rune::Taskbar::new().badge(n as u32, format!("{n} waiting")));
        }
    });
}

#[cfg(target_os = "macos")]
pub fn bounce_and_badge(n: usize) {
    use objc2::MainThreadMarker;
    use objc2_app_kit::{NSApplication, NSRequestUserAttentionType};
    badge(n);
    if std::env::var_os("HUDDLE_NO_SOUND").is_none() && !headless() {
        let _ = std::process::Command::new("/usr/bin/afplay").arg("/System/Library/Sounds/Glass.aiff").spawn();
    }
    let Some(mtm) = MainThreadMarker::new() else { return };
    let app = NSApplication::sharedApplication(mtm);
    if app.isActive() { return; }
    app.requestUserAttention(NSRequestUserAttentionType::InformationalRequest);
    for w in app.windows().iter() {
        if w.isVisible() { w.orderFrontRegardless(); }
    }
}

#[cfg(not(target_os = "macos"))]
pub fn bounce_and_badge(n: usize) { badge(n) }

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn a_saved_frame_must_still_be_on_screen() {
        let d = ((0, 0), (3024u32, 1964u32));
        let f = Frame { x: 200, y: 100, w: 2000, h: 1400, scale: 2.0 };
        assert!(frame_fits(&f, d));
        assert!(!frame_fits(&Frame { x: 5000, ..f }, d), "a monitor that is gone");
        assert!(!frame_fits(&Frame { y: -300, ..f }, d), "above the menu bar");
        assert!(!frame_fits(&Frame { w: 10, ..f }, d), "a sliver");
    }
}
