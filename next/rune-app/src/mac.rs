//! Arrival signal: Dock badge with the waiting count, one bounce, and the window brought forward
//! without taking key focus from whatever the user is typing in.

use std::cell::RefCell;

thread_local! {
    static WINDOW: RefCell<Option<rune::WindowHandle>> = const { RefCell::new(None) };
}

pub fn remember_window(w: &rune::WindowHandle) {
    WINDOW.with(|c| *c.borrow_mut() = Some(w.clone()));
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
