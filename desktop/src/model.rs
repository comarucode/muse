//! A song, written exactly as the phone writes it, so that playlists and
//! saved songs move between the two without conversion.

use std::collections::BTreeMap;

use serde::{Deserialize, Serialize};

pub const COVERS: [&str; 8] = ["vinyl", "tiles", "corona", "dunes", "light", "sphere", "orbit", "waves"];

fn vinyl() -> String {
    "vinyl".into()
}
fn music() -> String {
    "Музыка".into()
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct Track {
    pub id: i64,
    pub title: String,
    pub artist: String,
    #[serde(default = "music")]
    pub genre: String,
    #[serde(default)]
    pub seconds: i64,
    #[serde(default = "vinyl")]
    pub cover: String,
    #[serde(default)]
    pub art: Option<String>,
    #[serde(default)]
    pub endpoint: Option<String>,
    #[serde(default)]
    pub auth: Option<String>,
    #[serde(default)]
    pub hls: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub format: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub release_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub release_name: Option<String>,
    #[serde(default, skip_serializing_if = "BTreeMap::is_empty")]
    pub credits: BTreeMap<String, String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub provider: Option<String>,
    /// Found, but the rights holder keeps it locked: it does not play.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub locked: bool,
}

/// The phone's int key for a remote id: same text, same number on both.
pub fn key_of(key: &str) -> i64 {
    let mut h: i64 = 0;
    for c in key.encode_utf16() {
        h = (h * 31 + c as i64) & 0x3fff_ffff;
    }
    h
}

impl Track {
    #[allow(clippy::too_many_arguments)]
    pub fn make(key: &str, title: &str, artist: &str, genre: &str, seconds: i64, art: Option<String>, endpoint: &str) -> Track {
        let h = key_of(key);
        let genre = genre.trim();
        let genre = if genre.is_empty() {
            "Музыка".to_string()
        } else {
            let mut c = genre.chars();
            match c.next() {
                Some(f) => f.to_uppercase().collect::<String>() + c.as_str(),
                None => String::new(),
            }
        };
        Track {
            id: h + 1000,
            title: title.trim().to_string(),
            artist: artist.trim().to_string(),
            genre,
            seconds,
            cover: COVERS[(h % COVERS.len() as i64) as usize].to_string(),
            art: art.filter(|a| a.starts_with("http") && !a.contains("default_avatar")),
            endpoint: Some(endpoint.to_string()),
            auth: None,
            hls: false,
            format: None,
            release_id: None,
            release_name: None,
            credits: BTreeMap::new(),
            provider: None,
            locked: false,
        }
    }

    pub fn endpoint(&self) -> &str {
        self.endpoint.as_deref().unwrap_or("")
    }

    pub fn live(&self) -> bool {
        self.endpoint.is_some()
    }

    pub fn is_local(&self) -> bool {
        self.endpoint().starts_with("local:")
    }

    /// The service the song plays from.
    pub fn source(&self) -> &'static str {
        let e = self.endpoint();
        if e.starts_with("yt:") {
            "YouTube"
        } else if e.starts_with("ya:") {
            "Яндекс Музыка"
        } else if e.starts_with("vk:") {
            "ВК"
        } else if e.starts_with("sp:") {
            "Spotify"
        } else if e.starts_with("local:") {
            "Файл"
        } else if e.contains("soundcloud") {
            "SoundCloud"
        } else if e.contains("archive.org") {
            "Internet Archive"
        } else {
            ""
        }
    }

    pub fn length(&self) -> String {
        time(self.seconds as f64)
    }

    /// The first credited artist, for searching elsewhere.
    pub fn lead(&self) -> &str {
        self.artist.split(',').next().unwrap_or("").trim()
    }
}

pub fn time(s: f64) -> String {
    let s = s.max(0.0) as i64;
    if s >= 3600 {
        format!("{}:{:02}:{:02}", s / 3600, s / 60 % 60, s % 60)
    } else {
        format!("{}:{:02}", s / 60, s % 60)
    }
}

/// A list saved by the listener.
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub struct Playlist {
    pub id: u64,
    pub title: String,
    #[serde(default)]
    pub tracks: Vec<Track>,
    #[serde(default)]
    pub made: u64,
}

pub fn now_secs() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn key_matches_the_phone() {
        // Dart: for c in codeUnits: h = (h*31 + c) & 0x3fffffff
        assert_eq!(key_of("a"), 97);
        assert_eq!(key_of("ab"), 97 * 31 + 98);
        let t = Track::make("yt12345678901", "x", "y", "", 10, None, "yt:12345678901");
        assert_eq!(t.id, key_of("yt12345678901") + 1000);
    }

    #[test]
    fn reads_a_phone_track() {
        let j = r#"{"id":5,"title":"T","artist":"A","genre":"Поп","seconds":100,"cover":"tiles","art":null,"endpoint":"yt:abc","auth":null,"hls":false,"releaseName":"Альбом"}"#;
        let t: Track = serde_json::from_str(j).unwrap();
        assert_eq!(t.release_name.as_deref(), Some("Альбом"));
        let back = serde_json::to_string(&t).unwrap();
        assert!(back.contains("\"releaseName\":\"Альбом\""));
        assert!(!back.contains("locked"));
    }
}
