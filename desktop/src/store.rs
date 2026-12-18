//! Everything is kept as JSON files in the user's folder:
//! Windows `%APPDATA%\Muse`, Linux `~/.local/share/muse`, macOS
//! `~/Library/Application Support/Muse`.

use std::path::PathBuf;
use std::sync::OnceLock;

use serde_json::Value;

pub fn dir() -> PathBuf {
    static D: OnceLock<PathBuf> = OnceLock::new();
    D.get_or_init(|| {
        if let Some(d) = std::env::var_os("MUSE_HOME") {
            return PathBuf::from(d);
        }
        let base = dirs::data_dir().unwrap_or_else(|| PathBuf::from("."));
        let d = base.join(if cfg!(target_os = "linux") { "muse" } else { "Muse" });
        let _ = std::fs::create_dir_all(&d);
        d
    })
    .clone()
}

fn path(name: &str) -> PathBuf {
    dir().join(format!("{name}.json"))
}

pub fn read(name: &str) -> Option<Value> {
    let text = std::fs::read_to_string(path(name)).ok()?;
    serde_json::from_str(&text).ok()
}

pub fn read_as<T: serde::de::DeserializeOwned>(name: &str) -> Option<T> {
    serde_json::from_value(read(name)?).ok()
}

/// Written to a side file first and moved over, so that a crash or a power
/// cut never leaves half a library.
pub fn write(name: &str, v: &Value) {
    let _ = std::fs::create_dir_all(dir());
    let p = path(name);
    let tmp = p.with_extension("json.tmp");
    if let Ok(text) = serde_json::to_string(v) {
        if std::fs::write(&tmp, text).is_ok() {
            let _ = std::fs::rename(&tmp, &p);
        }
    }
}

pub fn write_as<T: serde::Serialize>(name: &str, v: &T) {
    if let Ok(j) = serde_json::to_value(v) {
        write(name, &j);
    }
}
