//! The look: warm paper surfaces, ink text, one violet light. Every colour the views use lives here.

use rune::{Color, Icon, Spring, TextStyle, oklch};

/// A theme as data: every colour the views use, as a named token. Built-ins live in `themes/*.json`;
/// drop more into `$HUDDLE_HOME/next-themes/` (see the README for the schema). A colour is `#rgb`,
/// `#rrggbb`, `#rrggbbaa` or `oklch(L C H)` / `oklch(L C H / A)`.
#[derive(Clone, Debug, serde::Deserialize)]
pub struct Theme {
    pub name: String,
    #[serde(default)]
    pub dark: bool,
    pub bg: String,
    pub card: String,
    pub ink: String,
    pub accent: String,
    #[serde(default)] pub rail: Option<String>,
    #[serde(default)] pub sunk: Option<String>,
    #[serde(default)] pub line: Option<String>,
    #[serde(default)] pub line_soft: Option<String>,
    #[serde(default)] pub ink2: Option<String>,
    #[serde(default)] pub ink3: Option<String>,
    #[serde(default)] pub accent_ink: Option<String>,
    #[serde(default)] pub accent_soft: Option<String>,
    #[serde(default)] pub on_accent: Option<String>,
    #[serde(default)] pub green: Option<String>,
    #[serde(default)] pub amber: Option<String>,
    #[serde(default)] pub red: Option<String>,
    #[serde(default)] pub shadow: Option<String>,
}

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

const BUILTIN: [&str; 3] = [include_str!("../themes/paper-blue.json"), include_str!("../themes/paper-orange.json"), include_str!("../themes/dark.json")];
pub const DEFAULT_THEME: &str = "Paper Blue";

/// Every theme, built-ins first, then the valid files of the user's theme folder; plus a note per file that was skipped.
pub fn themes() -> &'static (Vec<Theme>, Vec<String>) {
    static ALL: std::sync::OnceLock<(Vec<Theme>, Vec<String>)> = std::sync::OnceLock::new();
    ALL.get_or_init(|| {
        let loaded = load_themes(&huddle_core::wire::huddle_home().join("next-themes"));
        for n in &loaded.1 { eprintln!("huddle-rune: theme {n}"); }
        loaded
    })
}

fn load_themes(dir: &std::path::Path) -> (Vec<Theme>, Vec<String>) {
    let mut all: Vec<Theme> = BUILTIN.iter().map(|j| serde_json::from_str(j).expect("built-in theme")).collect();
    let mut notes = Vec::new();
    let mut files: Vec<_> = std::fs::read_dir(dir).into_iter().flatten().flatten().map(|e| e.path()).filter(|p| p.extension().is_some_and(|x| x == "json")).collect();
    files.sort();
    for f in files {
        let name = f.file_name().map(|n| n.to_string_lossy().to_string()).unwrap_or_default();
        let parsed = std::fs::read_to_string(&f).map_err(|e| e.to_string()).and_then(|t| serde_json::from_str::<Theme>(&t).map_err(|e| e.to_string()))
            .and_then(|t| Look::from_theme(&t).map(|_| t));
        match parsed {
            // A file with a built-in's name replaces it.
            Ok(t) => { all.retain(|o| !o.name.eq_ignore_ascii_case(&t.name)); all.push(t) }
            Err(e) => notes.push(format!("{name}: {e}")),
        }
    }
    (all, notes)
}

/// `#rgb`, `#rrggbb`, `#rrggbbaa` or `oklch(L C H [/ A])` as a colour.
pub fn parse_color(src: &str) -> Result<Color, String> {
    let s = src.trim();
    if let Some(h) = s.strip_prefix('#') {
        let p = |i: usize| h.get(i..i + 2).and_then(|x| u8::from_str_radix(x, 16).ok()).map(|v| v as f32 / 255.0);
        let (r, g, b, a) = match h.len() {
            3 => { let q = |i: usize| h.get(i..i + 1).and_then(|x| u8::from_str_radix(x, 16).ok()).map(|v| (v * 17) as f32 / 255.0); (q(0), q(1), q(2), Some(1.0)) }
            6 => (p(0), p(2), p(4), Some(1.0)),
            8 => (p(0), p(2), p(4), p(6)),
            _ => (None, None, None, None),
        };
        let dec = |c: f32| if c <= 0.04045 { c / 12.92 } else { ((c + 0.055) / 1.055).powf(2.4) };
        return match (r, g, b, a) { (Some(r), Some(g), Some(b), Some(a)) => Ok(Color { r: dec(r), g: dec(g), b: dec(b), a }), _ => Err(format!("bad colour {src:?}")) };
    }
    if let Some(inner) = s.strip_prefix("oklch(").and_then(|x| x.strip_suffix(')')) {
        let nums: Vec<f32> = inner.split(|c: char| c.is_whitespace() || c == '/').filter(|x| !x.is_empty()).filter_map(|x| x.parse().ok()).collect();
        if nums.len() == 3 || nums.len() == 4 { return Ok(rune::oklcha(nums[0], nums[1], nums[2], nums.get(3).copied().unwrap_or(1.0))); }
    }
    Err(format!("bad colour {src:?}"))
}

impl Look {
    /// The named theme (case-insensitive), or Paper Blue.
    pub fn named(name: &str) -> Look {
        let (all, _) = themes();
        let t = all.iter().find(|t| t.name.eq_ignore_ascii_case(name)).unwrap_or(&all[0]);
        Look::from_theme(t).unwrap_or_else(|_| Look::from_theme(&all[0]).expect("built-in theme"))
    }

    /// Resolves every token; the optional ones derive from the required four (bg, card, ink, accent).
    pub fn from_theme(t: &Theme) -> Result<Look, String> {
        let get = |v: &Option<String>, d: Color| -> Result<Color, String> { v.as_deref().map_or(Ok(d), parse_color) };
        let (bg, card, ink, accent) = (parse_color(&t.bg)?, parse_color(&t.card)?, parse_color(&t.ink)?, parse_color(&t.accent)?);
        let dark = t.dark;
        Ok(Look {
            dark, bg, card, ink, accent,
            rail: get(&t.rail, bg)?,
            sunk: get(&t.sunk, bg.mix(ink, 0.04))?,
            line: get(&t.line, bg.mix(ink, 0.16))?,
            line_soft: get(&t.line_soft, bg.mix(ink, 0.08))?,
            ink2: get(&t.ink2, card.mix(ink, 0.92))?,
            ink3: get(&t.ink3, card.mix(ink, 0.84))?,
            accent_ink: get(&t.accent_ink, accent)?,
            accent_soft: get(&t.accent_soft, accent.alpha(if dark { 0.16 } else { 0.10 }))?,
            on_accent: get(&t.on_accent, if accent.luminance() > 0.35 { Color::BLACK } else { Color::WHITE })?,
            green: get(&t.green, if dark { oklch(0.76, 0.14, 152.0) } else { oklch(0.50, 0.13, 152.0) })?,
            amber: get(&t.amber, if dark { oklch(0.80, 0.14, 75.0) } else { oklch(0.52, 0.12, 65.0) })?,
            red: get(&t.red, if dark { oklch(0.70, 0.17, 25.0) } else { oklch(0.55, 0.19, 25.0) })?,
            shadow: get(&t.shadow, Color::BLACK.alpha(if dark { 0.40 } else { 0.14 }))?,
        })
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
icon16!(PALETTE, "palette", r#"<path d="M8 2.5C4.9 2.5 2.5 4.8 2.5 7.8C2.5 10.9 5 13.5 8 13.5C9 13.5 9.4 12.9 9.4 12.3C9.4 11.6 8.8 11.4 8.8 10.6C8.8 9.9 9.4 9.5 10.2 9.5H11.5C12.7 9.5 13.5 8.6 13.5 7.6C13.5 4.7 11.1 2.5 8 2.5Z" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round" fill="none"/><circle cx="5.3" cy="7.3" r="0.9" fill="currentColor"/><circle cx="7.5" cy="5" r="0.9" fill="currentColor"/><circle cx="10.3" cy="5.6" r="0.9" fill="currentColor"/>"#);
icon16!(CHECKLIST, "checklist", r#"<path d="M7.5 4.5H13.5M7.5 11.5H13.5M2.5 4.5L3.5 5.5L5.5 3.5M2.5 11.5L3.5 12.5L5.5 10.5" stroke="currentColor" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round" fill="none"/>"#);

/// An answer as shown: the agent's "(Recommended)" suffix is a chip on the card, so it is dropped elsewhere.
pub fn bare(text: &str) -> String {
    text.replace(" (Recommended)", "")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn over(top: Color, under: Color) -> Color {
        Color { r: top.r * top.a + under.r * (1.0 - top.a), g: top.g * top.a + under.g * (1.0 - top.a), b: top.b * top.a + under.b * (1.0 - top.a), a: 1.0 }
    }
    fn contrast(a: Color, b: Color) -> f32 {
        let (x, y) = (a.luminance() + 0.05, b.luminance() + 0.05);
        x.max(y) / x.min(y)
    }

    #[test]
    fn colours_parse() {
        let c = parse_color("#2563EB").unwrap();
        assert!((c.b - 0.8308).abs() < 0.01 && c.a == 1.0, "{c:?}");
        assert!((parse_color("#2563EB80").unwrap().a - 0.5).abs() < 0.01);
        assert!(parse_color("oklch(0.5 0.1 200 / 0.5)").unwrap().a == 0.5);
        assert!(parse_color("#12").is_err() && parse_color("blue").is_err());
    }

    #[test]
    fn user_themes_drop_in_and_bad_ones_are_reported() {
        let dir = std::env::temp_dir().join(format!("hn-themes-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join("mint.json"), r##"{"name":"Mint","bg":"#fff","card":"#fff","ink":"#102","accent":"#0a7a5a"}"##).unwrap();
        std::fs::write(dir.join("broken.json"), r##"{"name":"Broken","bg":"#fff","card":"#fff","ink":"#102","accent":"teal"}"##).unwrap();
        std::fs::write(dir.join("notes.txt"), "ignored").unwrap();
        let (all, notes) = load_themes(&dir);
        assert!(all.iter().any(|t| t.name == "Mint") && !all.iter().any(|t| t.name == "Broken"));
        assert_eq!(all.len(), 4);
        assert!(notes.len() == 1 && notes[0].starts_with("broken.json"), "{notes:?}");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn a_minimal_theme_derives_the_rest() {
        let t: Theme = serde_json::from_str(r##"{"name":"Mini","bg":"#fff","card":"#fff","ink":"#111","accent":"#0a5"}"##).unwrap();
        let l = Look::from_theme(&t).unwrap();
        assert!(contrast(l.ink2, l.card) > 4.5 && contrast(l.ink3, l.card) > 3.0);
        assert!(Look::from_theme(&Theme { accent: "nope".into(), ..t }).is_err());
    }

    /// Every built-in theme keeps text readable (WCAG AA, 4.5:1) on every surface it is drawn on.
    #[test]
    fn built_in_themes_meet_aa_contrast() {
        let mut bad = Vec::new();
        for j in BUILTIN {
            let t: Theme = serde_json::from_str(j).unwrap();
            let l = Look::from_theme(&t).unwrap();
            let surfaces = [("bg", l.bg), ("rail", l.rail), ("card", l.card), ("sunk", l.sunk)];
            let tinted = over(l.accent_soft, l.card);
            let mut check = |what: &str, fg: Color, bg: Color| { let c = contrast(fg, bg); if c < 4.5 { bad.push(format!("{}: {what} {c:.2}", t.name)); } };
            for (n, s) in surfaces {
                for (fname, f) in [("ink", l.ink), ("ink2", l.ink2), ("ink3", l.ink3)] { check(&format!("{fname} on {n}"), f, s); }
            }
            for (n, f) in [("accent_ink", l.accent_ink), ("accent", l.accent), ("green", l.green), ("amber", l.amber), ("red", l.red)] {
                check(&format!("{n} on card"), f, l.card);
                check(&format!("{n} on sunk"), f, l.sunk);
            }
            check("accent_ink on its tint", l.accent_ink, tinted);
            check("on_accent on accent", l.on_accent, l.accent);
            check("ink on the selected-card tint", l.ink, tinted);
            check("ink2 on the selected-card tint", l.ink2, tinted);
            check("bubble: ink on ink@6%", l.ink, over(l.ink.alpha(0.06), l.rail));
            check("undo pill: card on ink", l.card, l.ink);
            // A glyph on a tinted badge needs 3:1 (WCAG non-text), not the text ratio.
            assert!(contrast(l.amber, over(l.amber.alpha(0.18), l.card)) >= 3.0, "{} amber glyph on its badge", t.name);
            check("red on red@9%", l.red, over(l.red.alpha(0.09), l.card));
            assert!(contrast(l.line, l.card) > 1.3, "{} borders must be visible", t.name);
        }
        assert!(bad.is_empty(), "{bad:#?}");
    }
}
