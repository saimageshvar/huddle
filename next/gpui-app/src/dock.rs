use objc2_app_kit::{NSApplication, NSRequestUserAttentionType};
use objc2_foundation::{MainThreadMarker, NSString};

/// Dock badge with the number of calls waiting.
pub fn badge(n: usize) {
    let Some(mtm) = MainThreadMarker::new() else { return };
    let tile = NSApplication::sharedApplication(mtm).dockTile();
    let label = (n > 0).then(|| NSString::from_str(&n.to_string()));
    tile.setBadgeLabel(label.as_deref());
}

/// A call arrived: bounce once and float the window up without taking key focus from the app in use.
pub fn attention(n: usize) {
    badge(n);
    let Some(mtm) = MainThreadMarker::new() else { return };
    let app = NSApplication::sharedApplication(mtm);
    if app.isActive() { return; }
    app.requestUserAttention(NSRequestUserAttentionType::InformationalRequest);
    for w in app.windows().iter() { w.orderFrontRegardless(); }
}
