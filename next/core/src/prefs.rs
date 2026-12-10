use crate::wire::huddle_home;
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Prefs {
    pub model: String,
    pub effort: String,
    /// Name of the colour theme the Rune app uses (older prefs files have none).
    #[serde(default = "default_theme")]
    pub theme: String,
}

fn default_theme() -> String { "Paper Blue".into() }

impl Default for Prefs {
    fn default() -> Self { Prefs { model: "sonnet".into(), effort: "medium".into(), theme: default_theme() } }
}

impl Prefs {
    fn path() -> std::path::PathBuf { huddle_home().join("next-prefs.json") }
    pub fn load() -> Self {
        std::fs::read(Self::path()).ok().and_then(|d| serde_json::from_slice(&d).ok()).unwrap_or_default()
    }
    pub fn save(&self) {
        let _ = std::fs::create_dir_all(huddle_home());
        let _ = std::fs::write(Self::path(), serde_json::to_vec_pretty(self).unwrap());
    }
}
