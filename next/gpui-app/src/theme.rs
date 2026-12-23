use gpui::{rgb, rgba, App, Hsla, Window};
use gpui_component::{ActiveTheme, Theme, ThemeMode};

pub const UI_FONT: &str = ".SystemUIFont";
pub const MONO_FONT: &str = "Menlo";

#[derive(Clone, Copy)]
pub struct Pal {
    pub bg: Hsla,
    pub rail: Hsla,
    pub surface: Hsla,
    pub raised: Hsla,
    pub fg: Hsla,
    pub muted: Hsla,
    pub faint: Hsla,
    pub border: Hsla,
    pub border_strong: Hsla,
    pub accent: Hsla,
    pub accent_fg: Hsla,
    pub accent_soft: Hsla,
    pub accent_line: Hsla,
    pub green: Hsla,
    pub green_soft: Hsla,
    pub amber: Hsla,
    pub amber_soft: Hsla,
    pub red: Hsla,
    pub red_soft: Hsla,
    pub code_bg: Hsla,
    pub scrim: Hsla,
    pub dark: bool,
}

fn c(x: u32) -> Hsla { rgb(x).into() }
fn a(x: u32) -> Hsla { rgba(x).into() }

pub fn light() -> Pal {
    Pal {
        bg: c(0xF6F4F0), rail: c(0xEFECE6), surface: c(0xFFFFFF), raised: c(0xFBFAF8),
        fg: c(0x1E1C19), muted: c(0x67625A), faint: c(0x9A958C),
        border: c(0xE4DFD7), border_strong: c(0xCBC5BB),
        accent: c(0x5B58D6), accent_fg: c(0xFFFFFF), accent_soft: a(0x5B58D614), accent_line: a(0x5B58D670),
        green: c(0x2C8A57), green_soft: a(0x2C8A571A), amber: c(0xA86B12), amber_soft: a(0xD9961F22),
        red: c(0xC2413A), red_soft: a(0xC2413A18), code_bg: c(0xF4F2EE), scrim: a(0x1E1C1926), dark: false,
    }
}

pub fn dark() -> Pal {
    Pal {
        bg: c(0x161514), rail: c(0x121110), surface: c(0x1E1D1B), raised: c(0x242220),
        fg: c(0xECE8E1), muted: c(0xA49F96), faint: c(0x77726B),
        border: c(0x2E2C29), border_strong: c(0x46433E),
        accent: c(0x9290FA), accent_fg: c(0x12111F), accent_soft: a(0x9290FA1F), accent_line: a(0x9290FA80),
        green: c(0x62C48F), green_soft: a(0x62C48F1F), amber: c(0xE3AA4A), amber_soft: a(0xE3AA4A22),
        red: c(0xEF6F63), red_soft: a(0xEF6F631F), code_bg: c(0x1A1917), scrim: a(0x00000066), dark: true,
    }
}

pub fn pal(cx: &App) -> Pal { if cx.theme().is_dark() { dark() } else { light() } }

/// Switches light/dark and repaints the component library in our palette so inputs and markdown match.
pub fn apply(mode: ThemeMode, window: Option<&mut Window>, cx: &mut App) {
    Theme::change(mode, window, cx);
    let p = if mode.is_dark() { dark() } else { light() };
    let t = Theme::global_mut(cx);
    t.font_family = UI_FONT.into();
    t.mono_font_family = MONO_FONT.into();
    let k = &mut t.colors;
    k.background = p.surface; // inputs and popovers sit on white; our own views paint p.bg themselves
    k.foreground = p.fg;
    k.border = p.border;
    k.input = p.border_strong;
    k.ring = p.accent_line;
    k.caret = p.accent;
    k.selection = p.accent_line.opacity(0.45);
    k.primary = p.accent;
    k.primary_hover = p.accent.opacity(0.9);
    k.primary_active = p.accent.opacity(0.8);
    k.primary_foreground = p.accent_fg;
    k.muted = p.code_bg;
    k.muted_foreground = p.muted;
    k.accent = p.accent_soft;
    k.accent_foreground = p.fg;
    k.popover = p.surface;
    k.popover_foreground = p.fg;
    k.link = p.accent;
    k.table = p.surface;
    k.table_even = p.raised;
    k.table_head = p.code_bg;
    k.table_head_foreground = p.muted;
    k.table_hover = p.raised;
    k.table_row_border = p.border;
    k.scrollbar = gpui::transparent_black();
    k.scrollbar_thumb = p.border_strong;
    // Light code comments read loud in the stock theme; mute them to match dark.
    let mut ht = (*t.highlight_theme).clone();
    if let Ok(st) = serde_json::from_value(serde_json::json!({ "color": if mode.is_dark() { "#7a766f" } else { "#8c877c" }, "font_style": "italic" })) {
        ht.style.syntax.comment = Some(st);
        // Light keywords in the stock theme are pure blue; pull them toward our indigo so code sits in the palette.
        if !mode.is_dark() {
            if let Ok(k) = serde_json::from_value(serde_json::json!({ "color": "#5b58d6" })) { ht.style.syntax.keyword = Some(k); }
        }
        t.highlight_theme = std::sync::Arc::new(ht);
    }
    Theme::sync_base(cx);
}
