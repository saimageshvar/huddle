//! The look: warm paper surfaces, ink text, one violet light. Every colour the views use lives here.

use rune::{Color, Icon, Spring, TextStyle, oklch};

#[derive(Clone, Copy)]
pub struct Look {
    pub dark: bool,
    pub bg: Color,
    pub rail: Color,
    pub card: Color,
    pub sunk: Color,
    pub line: Color,
    pub line_soft: Color,
    pub ink: Color,
    pub ink2: Color,
    pub ink3: Color,
    pub accent: Color,
    pub accent_ink: Color,
    pub accent_soft: Color,
    pub on_accent: Color,
    pub green: Color,
    pub amber: Color,
    pub red: Color,
    pub shadow: Color,
}

impl Look {
    pub fn new(dark: bool) -> Look {
        if dark {
            Look {
                dark,
                bg: oklch(0.205, 0.008, 70.0),
                rail: oklch(0.180, 0.008, 70.0),
                card: oklch(0.245, 0.009, 70.0),
                sunk: oklch(0.215, 0.008, 70.0),
                line: oklch(0.345, 0.010, 70.0),
                line_soft: oklch(0.275, 0.009, 70.0),
                ink: oklch(0.945, 0.008, 80.0),
                ink2: oklch(0.780, 0.012, 75.0),
                ink3: oklch(0.680, 0.012, 75.0),
                accent: oklch(0.700, 0.150, 285.0),
                accent_ink: oklch(0.800, 0.110, 285.0),
                accent_soft: oklch(0.700, 0.150, 285.0).alpha(0.16),
                on_accent: oklch(0.180, 0.030, 285.0),
                green: oklch(0.760, 0.140, 152.0),
                amber: oklch(0.800, 0.140, 75.0),
                red: oklch(0.700, 0.170, 25.0),
                shadow: Color::BLACK.alpha(0.40),
            }
        } else {
            Look {
                dark,
                bg: oklch(0.958, 0.008, 85.0),
                rail: oklch(0.940, 0.010, 85.0),
                card: oklch(0.993, 0.003, 85.0),
                sunk: oklch(0.945, 0.009, 85.0),
                line: oklch(0.885, 0.012, 80.0),
                line_soft: oklch(0.925, 0.010, 80.0),
                ink: oklch(0.250, 0.015, 60.0),
                ink2: oklch(0.440, 0.016, 60.0),
                ink3: oklch(0.545, 0.014, 60.0),
                accent: oklch(0.520, 0.190, 285.0),
                accent_ink: oklch(0.470, 0.190, 285.0),
                accent_soft: oklch(0.520, 0.190, 285.0).alpha(0.10),
                on_accent: oklch(0.990, 0.005, 285.0),
                green: oklch(0.560, 0.130, 152.0),
                amber: oklch(0.620, 0.140, 65.0),
                red: oklch(0.560, 0.190, 25.0),
                shadow: oklch(0.30, 0.03, 60.0).alpha(0.16),
            }
        }
    }

    /// Countdown colour: amber under five minutes, red once it has run out.
    pub fn time(&self, secs: i64) -> Color {
        if secs <= 0 { self.red } else if secs < 300 { self.amber } else { self.ink3 }
    }

    pub fn kit(&self) -> rune_kit::Kit {
        let mut k = rune_kit::Kit::from_palette(rune_kit::PaletteSeed { bg: self.card, fg: self.ink, accent: self.accent });
        k.c.border_focus = self.accent;
        k
    }
}

pub fn ui(size: f32, weight: f32) -> TextStyle {
    TextStyle::new(size, weight).lh((size * 1.38).round())
}
pub fn mono(size: f32) -> TextStyle {
    TextStyle::new(size, 400.0).mono().lh((size * 1.5).round())
}
pub fn nums(size: f32, weight: f32) -> TextStyle {
    ui(size, weight).features("'tnum' 1")
}

pub const QUESTION: TextStyle = TextStyle::new(22.0, 560.0).lh(30.0).tracking(-0.3);
pub const LABEL: TextStyle = TextStyle::new(15.0, 560.0).lh(20.0);
pub const BODY: TextStyle = TextStyle::new(13.5, 400.0).lh(19.0);
pub const SMALL: TextStyle = TextStyle::new(12.0, 500.0).lh(16.0);
pub const TINY: TextStyle = TextStyle::new(11.0, 560.0).lh(14.0);

/// Springs: picks land with a little life, panels glide, the send flight bounces once.
pub const PICK: Spring = Spring::new(0.38, 0.28);
pub const GLIDE: Spring = Spring::new(0.42, 0.06);
pub const FLIGHT: Spring = Spring::new(0.62, 0.22);
pub const POP: Spring = Spring::new(0.30, 0.45);

macro_rules! icon16 {
    ($id:ident, $name:literal, $body:literal) => {
        pub static $id: Icon = Icon { name: $name, view: 16.0, body: $body };
    };
}

icon16!(CHECK, "check", r#"<path d="M3.5 8.5L6.5 11.5L12.5 4.5" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round" fill="none"/>"#);
icon16!(SEND, "send", r#"<path d="M8 12.5V3.5M4.5 7L8 3.5L11.5 7" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" fill="none"/>"#);
icon16!(CHAT, "chat", r#"<path d="M2.5 3.5H13.5V10.5H8L5 13V10.5H2.5V3.5Z" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round" fill="none"/>"#);
icon16!(NOTE, "note", r#"<path d="M3.5 2.5H10L12.5 5V13.5H3.5V2.5Z M6 7H10 M6 9.5H10" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round" fill="none"/>"#);
icon16!(CLOSE, "close", r#"<path d="M4.5 4.5L11.5 11.5M11.5 4.5L4.5 11.5" stroke="currentColor" stroke-width="1.3" stroke-linecap="round" fill="none"/>"#);
icon16!(SPARK, "spark", r#"<path d="M8 2L9.3 6.7L14 8L9.3 9.3L8 14L6.7 9.3L2 8L6.7 6.7Z" fill="currentColor"/>"#);
icon16!(RETRY, "retry", r#"<path d="M12.5 8A4.5 4.5 0 1 1 11.2 4.8 M12.5 2.5V5H10" stroke="currentColor" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round" fill="none"/>"#);
icon16!(STOP, "stop", r#"<rect x="4.5" y="4.5" width="7" height="7" rx="1.5" fill="currentColor"/>"#);
icon16!(BRANCH, "branch", r#"<path d="M5 3V13 M5 9C5 7 11 8 11 5 M11 3.5V5" stroke="currentColor" stroke-width="1.2" stroke-linecap="round" fill="none"/><circle cx="5" cy="3" r="1.3" fill="currentColor"/><circle cx="11" cy="3.5" r="1.3" fill="currentColor"/><circle cx="5" cy="13" r="1.3" fill="currentColor"/>"#);
icon16!(UNDO, "undo", r#"<path d="M5.5 4.5L3 7L5.5 9.5 M3 7H10C11.7 7 13 8.3 13 10S11.7 13 10 13H8" stroke="currentColor" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round" fill="none"/>"#);
icon16!(COPY, "copy", r#"<rect x="5.5" y="5.5" width="8" height="8" rx="1.5" stroke="currentColor" stroke-width="1.2" fill="none"/><path d="M10.5 3.5V3A1 1 0 0 0 9.5 2H3.5A1 1 0 0 0 2.5 3V9A1 1 0 0 0 3.5 10H4" stroke="currentColor" stroke-width="1.2" fill="none"/>"#);
icon16!(CHEVRON, "chevron", r#"<path d="M6 4L10 8L6 12" stroke="currentColor" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round" fill="none"/>"#);
icon16!(SEARCH, "search", r#"<circle cx="7" cy="7" r="4.2" stroke="currentColor" stroke-width="1.3" fill="none"/><path d="M10.2 10.2L13.5 13.5" stroke="currentColor" stroke-width="1.3" stroke-linecap="round"/>"#);
icon16!(CHECKLIST, "checklist", r#"<path d="M7.5 4.5H13.5M7.5 11.5H13.5M2.5 4.5L3.5 5.5L5.5 3.5M2.5 11.5L3.5 12.5L5.5 10.5" stroke="currentColor" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round" fill="none"/>"#);

/// An answer as shown: the agent's "(Recommended)" suffix is a chip on the card, so it is dropped elsewhere.
pub fn bare(text: &str) -> String {
    text.replace(" (Recommended)", "")
}
